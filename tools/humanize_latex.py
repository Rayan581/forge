r"""Automate humanizing LaTeX report chapters via a visible Selenium browser.

Parses .tex files section-by-section, skips tables/figures/equations/headings,
protects inline LaTeX commands (\cite, \ref, \textbf, math, etc.) with tokens,
splits prose into <= max_words chunks (default 180 for a 200-word site limit),
drives a visible Edge/Chrome session where the user completes any anti-bot check,
and writes the humanized prose back with LaTeX restored.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import sys
import time
from dataclasses import dataclass
from pathlib import Path

DEFAULT_URL = "https://aihumanize.io/"
DEFAULT_CHAPTERS_DIR = (
    Path(__file__).resolve().parent.parent
    / "docs"
    / "reports"
    / "final1_report"
    / "latex"
    / "rewritten_voice"
    / "chapters"
)
DEFAULT_STATE_FILE = (
    Path(__file__).resolve().parent.parent / "scratch" / ".humanize_progress.json"
)
DEFAULT_PROFILE_DIR = (
    Path(__file__).resolve().parent.parent / "scratch" / ".humanizer_browser_profile"
)

SKIP_ENVS = {
    "table",
    "table*",
    "longtable",
    "tabular",
    "figure",
    "figure*",
    "equation",
    "equation*",
    "align",
    "align*",
    "gather",
    "gather*",
    "tikzpicture",
    "lstlisting",
    "verbatim",
}

STRUCTURAL_CMD_RE = re.compile(
    r"^\s*\\(?:"
    r"chapter|section|subsection|subsubsection|paragraph|subparagraph|"
    r"label|caption|includegraphics|centering|newpage|clearpage|"
    r"cleardoublepage|vspace|hspace|noindent|toprule|midrule|bottomrule|"
    r"begin|end|IfFileExists"
    r")\b"
)

INLINE_PROTECT_RE = re.compile(
    r"(?:"
    r"~?\\(?:cite[a-zA-Z]*|ref|eqref|pageref|label)\{[^{}]*\}"
    r"|\$[^$\n]+\$"
    r"|\\\\"
    r"|\\[$&_#%{}\-,~ ]"
    r"|\\[a-zA-Z]+\*?(?:\[[^\]]*\])?(?:\{(?:[^{}]|\{(?:[^{}]|\{[^{}]*\})*\})*\})*"
    r"|``|''"
    r")"
)


@dataclass
class ProseBlock:
    """One editable prose paragraph extracted from a .tex file."""

    section: str
    start_line: int
    end_line: int  # exclusive
    prefix: str  # e.g. "    \\item "
    raw_body: str


def _env_name(line: str, kind: str) -> str | None:
    m = re.match(rf"^\s*\\{kind}\{{([^}}]+)\}}", line)
    return m.group(1).strip() if m else None


def extract_prose_blocks(lines: list[str]) -> list[ProseBlock]:
    """Extract editable prose paragraphs while skipping tables, figures, math, and headings."""
    blocks: list[ProseBlock] = []
    skip_stack: list[str] = []
    current_section = "Preamble"
    buf: list[str] = []
    buf_start = 0
    buf_prefix = ""

    def flush(end_idx: int) -> None:
        nonlocal buf, buf_start, buf_prefix
        if buf:
            body = " ".join(s.strip() for s in buf).strip()
            if body and len(re.findall(r"[A-Za-z0-9]+", body)) >= 4:
                blocks.append(
                    ProseBlock(
                        section=current_section,
                        start_line=buf_start,
                        end_line=end_idx,
                        prefix=buf_prefix,
                        raw_body=body,
                    )
                )
        buf = []
        buf_prefix = ""

    for idx, line in enumerate(lines):
        stripped = line.strip()

        if skip_stack:
            end_env = _env_name(line, "end")
            if end_env and end_env == skip_stack[-1]:
                skip_stack.pop()
            continue

        beg_env = _env_name(line, "begin")
        if beg_env in SKIP_ENVS:
            flush(idx)
            skip_stack.append(beg_env)
            continue

        sec_m = re.match(
            r"^\s*\\(?:chapter|section|subsection|subsubsection)\*?\{([^}]+)\}", line
        )
        if sec_m:
            flush(idx)
            current_section = sec_m.group(1).strip()
            continue

        if not stripped or stripped.startswith("%") or STRUCTURAL_CMD_RE.match(line):
            flush(idx)
            continue

        item_m = re.match(r"^(\s*\\item(?:\[[^\]]*\])?\s+)(.+)$", line)
        if item_m:
            flush(idx)
            buf_start = idx
            buf_prefix = item_m.group(1)
            buf = [item_m.group(2)]
            continue

        if not buf:
            buf_start = idx
            buf_prefix = re.match(r"^(\s*)", line).group(1)
        buf.append(line)

    flush(len(lines))
    return blocks


def protect_inline(text: str) -> tuple[str, dict[str, str]]:
    """Replace inline LaTeX commands and math with short [T0], [T1]... placeholders."""
    tokens: dict[str, str] = {}

    def _repl(match: re.Match[str]) -> str:
        raw = match.group(0)
        key = f"[T{len(tokens)}]"
        tokens[key] = raw
        # Add a leading space for ~\\cite / ~\\ref so humanizers don't merge/drop the token
        return f" {key}" if raw.startswith("~") else key

    return INLINE_PROTECT_RE.sub(_repl, text), tokens


def restore_inline(text: str, tokens: dict[str, str]) -> tuple[str, list[str]]:
    """Restore [T0], [T1]... placeholders back to original LaTeX. Returns (restored, missing)."""
    restored = text
    missing: list[str] = []
    for key, original in tokens.items():
        idx = key[2:-1]
        if original.startswith("~"):
            pattern = re.compile(rf"\s*\[\s*T\s*{re.escape(idx)}\s*\]", re.IGNORECASE)
        else:
            pattern = re.compile(rf"\[\s*T\s*{re.escape(idx)}\s*\]", re.IGNORECASE)
        if pattern.search(restored):
            restored = pattern.sub(lambda _m, val=original: val, restored, count=1)
        else:
            missing.append(original)
    # Remove any extra/hallucinated [T*] tokens invented by the humanizer
    restored = re.sub(r"\s*\[\s*T\s*\d+\s*\]", "", restored, flags=re.IGNORECASE)
    return restored, missing


def word_count(text: str) -> int:
    return len(text.split())


def split_into_chunks(text: str, max_words: int) -> list[str]:
    """Split text into <= max_words chunks at sentence boundaries."""
    if word_count(text) <= max_words:
        return [text]

    sentences = re.split(r"(?<=[.!?])\s+", text.strip())
    chunks: list[str] = []
    cur: list[str] = []
    cur_words = 0

    for sent in sentences:
        sw = word_count(sent)
        if sw > max_words:
            if cur:
                chunks.append(" ".join(cur))
                cur, cur_words = [], 0
            words = sent.split()
            for i in range(0, len(words), max_words):
                chunks.append(" ".join(words[i : i + max_words]))
            continue

        if cur and cur_words + sw > max_words:
            chunks.append(" ".join(cur))
            cur = [sent]
            cur_words = sw
        else:
            cur.append(sent)
            cur_words += sw

    if cur:
        chunks.append(" ".join(cur))
    return chunks


# ---------------------------------------------------------------------------
# Selenium automation (visible browser; user completes any Cloudflare/CAPTCHA)
# ---------------------------------------------------------------------------


def launch_browser(browser: str, profile_dir: Path):
    from selenium import webdriver

    profile_dir.mkdir(parents=True, exist_ok=True)
    if browser == "chrome":
        opts = webdriver.ChromeOptions()
        opts.add_argument(f"--user-data-dir={profile_dir}")
        opts.add_argument("--disable-blink-features=AutomationControlled")
        return webdriver.Chrome(options=opts)

    opts = webdriver.EdgeOptions()
    opts.add_argument(f"--user-data-dir={profile_dir}")
    opts.add_argument("--disable-blink-features=AutomationControlled")
    return webdriver.Edge(options=opts)


def _find_first_visible(driver, selectors: list[tuple[str, str]]):
    from selenium.webdriver.common.by import By

    by_map = {"css": By.CSS_SELECTOR, "xpath": By.XPATH}
    for kind, sel in selectors:
        for el in driver.find_elements(by_map[kind], sel):
            try:
                if el.is_displayed() and el.is_enabled():
                    return el
            except Exception:
                continue
    return None


def _set_input_text(driver, el, text: str) -> None:
    tag = (el.tag_name or "").lower()
    driver.execute_script("arguments[0].scrollIntoView({block: 'center'}); arguments[0].focus();", el)
    if tag in ("textarea", "input"):
        driver.execute_script(
            """
            const el = arguments[0], val = arguments[1];
            const proto = el.tagName === 'TEXTAREA'
              ? window.HTMLTextAreaElement.prototype
              : window.HTMLInputElement.prototype;
            const setter = Object.getOwnPropertyDescriptor(proto, 'value').set;
            setter.call(el, val);
            el.dispatchEvent(new Event('input', { bubbles: true }));
            el.dispatchEvent(new Event('change', { bubbles: true }));
            """,
            el,
            text,
        )
    else:
        driver.execute_script(
            """
            const el = arguments[0], val = arguments[1];
            el.focus();
            el.innerText = val;
            el.dispatchEvent(new InputEvent('input', { bubbles: true, data: val }));
            el.dispatchEvent(new KeyboardEvent('keyup', { bubbles: true }));
            el.dispatchEvent(new Event('change', { bubbles: true }));
            """,
            el,
            text,
        )


def _clean_output_text(raw: str) -> str:
    """Strip trailing '72 words' counter if captured from the output container."""
    return re.sub(r"\n\s*\d+\s+words?\s*$", "", raw.strip(), flags=re.IGNORECASE).strip()


def _is_loading_text(text: str) -> bool:
    low = text.lower()
    return (
        not text
        or "humanizing ai text" in low
        or "processing" in low
        or re.fullmatch(r"\d+\s+words?", low) is not None
    )


def _read_element_text(el) -> str:
    tag = (el.tag_name or "").lower()
    if tag in ("textarea", "input"):
        return (el.get_attribute("value") or "").strip()
    return (el.text or "").strip()


def humanize_via_browser(
    driver,
    chunk_text: str,
    input_sel: str | None,
    button_sel: str | None,
    output_sel: str | None,
    timeout_s: int = 45,
) -> str:
    """Paste chunk_text into the page, click Humanize, and wait for new output."""
    input_candidates = (
        [("css", input_sel)]
        if input_sel
        else [
            ("css", "#tmessage"),
            ("css", "textarea"),
            ("css", "[contenteditable='true']"),
        ]
    )
    btn_candidates = (
        [("css", button_sel)]
        if button_sel
        else [
            (
                "xpath",
                "//button[contains(translate(normalize-space(.), 'ABCDEFGHIJKLMNOPQRSTUVWXYZ', 'abcdefghijklmnopqrstuvwxyz'), 'humanize')]",
            ),
            (
                "xpath",
                "//*[@role='button' or self::a or self::div][contains(translate(normalize-space(.), 'ABCDEFGHIJKLMNOPQRSTUVWXYZ', 'abcdefghijklmnopqrstuvwxyz'), 'humanize') and not(.//*[contains(translate(normalize-space(.), 'ABCDEFGHIJKLMNOPQRSTUVWXYZ', 'abcdefghijklmnopqrstuvwxyz'), 'humanize')])]",
            ),
            ("css", "button[type='submit']"),
        ]
    )

    inp = _find_first_visible(driver, input_candidates)
    if inp is None:
        raise RuntimeError(
            "Could not find input box. Complete verification or pass --input-sel."
        )

    def _find_output_el():
        from selenium.webdriver.common.by import By

        if output_sel:
            return _find_first_visible(driver, [("css", output_sel)])
        candidates = [
            e
            for e in driver.find_elements(
                By.CSS_SELECTOR,
                "textarea, [contenteditable='true'], [class*='output'], [id*='output'], [class*='result']",
            )
            if e != inp and e.is_displayed()
        ]
        return candidates[0] if candidates else None

    out_el = _find_output_el()
    try:
        prev_out = _read_element_text(out_el) if out_el is not None else ""
    except Exception:
        prev_out = ""
    _set_input_text(driver, inp, chunk_text)
    time.sleep(0.5)

    btn = _find_first_visible(driver, btn_candidates)
    if btn is None:
        raise RuntimeError(
            "Could not find Humanize button. Pass --button-sel to specify its CSS selector."
        )
    try:
        btn.click()
    except Exception:
        driver.execute_script("arguments[0].click();", btn)

    deadline = time.time() + timeout_s
    last_seen = ""
    stable_ticks = 0
    while time.time() < deadline:
        time.sleep(0.8)
        try:
            if out_el is None:
                out_el = _find_output_el()
            if out_el is None:
                continue
            cur = _read_element_text(out_el)
        except Exception:
            out_el = None
            continue

        if cur and cur != prev_out and cur != chunk_text:
            low_cur = cur.lower()
            if "limit exceeded" in low_cur or "unlock at the lowest price" in low_cur:
                raise RuntimeError("Word limit / paywall banner appeared in output.")
            cleaned = _clean_output_text(cur)
            if _is_loading_text(cleaned):
                last_seen = ""
                stable_ticks = 0
                continue
            if cleaned == last_seen:
                stable_ticks += 1
                if stable_ticks >= 2:
                    return cleaned
            else:
                last_seen = cleaned
                stable_ticks = 0

    raise TimeoutError(
        "Timed out waiting for humanized output. Pass --output-sel or check the browser."
    )


# ---------------------------------------------------------------------------
# State & file runner
# ---------------------------------------------------------------------------


def load_progress(path: Path) -> dict:
    if path.exists():
        data = json.loads(path.read_text(encoding="utf-8"))
        if "chunks" not in data:
            return {"chunks": data, "completed_files": []}
        return data
    return {"chunks": {}, "completed_files": []}


def save_progress(path: Path, data: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False), encoding="utf-8")


def chunk_hash(file_name: str, text: str) -> str:
    return hashlib.sha256(f"{file_name}::{text}".encode("utf-8")).hexdigest()[:16]


def resolve_targets(path_arg: Path, include_all: bool) -> list[Path]:
    if path_arg.is_file():
        return [path_arg]
    files = sorted(path_arg.glob("*.tex"))
    if include_all:
        return files
    wanted = []
    for f in files:
        if f.name.startswith("chapter") or f.name in (
            "04_abstract.tex",
            "06_executive_summary.tex",
            "conclusion.tex",
        ):
            wanted.append(f)
    return wanted


def process_file(
    tex_path: Path,
    max_words: int,
    dry_run: bool,
    driver,
    progress: dict,
    state_path: Path,
    args: argparse.Namespace,
) -> tuple[int, int]:
    chunks_cache: dict[str, str] = progress["chunks"]
    completed_files: list[str] = progress["completed_files"]

    if not dry_run and not args.no_resume and tex_path.name in completed_files:
        print("  [SKIP] Already completed in a previous run (use --no-resume to force).")
        return 0, 0

    original = tex_path.read_text(encoding="utf-8")
    lines = original.splitlines()
    blocks = extract_prose_blocks(lines)

    eligible: list[tuple[ProseBlock, dict[str, str], list[str]]] = []
    for b in blocks:
        protected, tokens = protect_inline(b.raw_body)
        non_token_words = re.sub(r"\[T\d+\]", "", protected).split()
        if len(non_token_words) < args.min_words:
            continue
        chunks = split_into_chunks(protected, max_words)
        eligible.append((b, tokens, chunks))

    file_total_chunks = sum(len(chunks) for _, _, chunks in eligible)
    total_chunks = 0
    done_chunks = 0
    updated_blocks = 0
    replacements: list[tuple[int, int, str]] = []

    for b, tokens, chunks in eligible:
        total_chunks += len(chunks)

        if dry_run:
            print(
                f"  [{b.section}] L{b.start_line + 1}-L{b.end_line}: "
                f"{len(chunks)} chunk(s), words={[word_count(c) for c in chunks]}, "
                f"tokens={len(tokens)}"
            )
            continue

        out_chunks: list[str] = []
        for ci, chunk in enumerate(chunks, start=1):
            done_chunks += 1
            pct = (done_chunks / max(file_total_chunks, 1)) * 100.0
            left = file_total_chunks - done_chunks
            key = chunk_hash(tex_path.name, chunk)
            if key in chunks_cache and not args.no_resume:
                print(
                    f"  [{done_chunks}/{file_total_chunks} | {pct:5.1f}% | {left} left] "
                    f"(cached) {tex_path.name} [{b.section}]"
                )
                out_chunks.append(chunks_cache[key])
                continue

            print(
                f"  [{done_chunks}/{file_total_chunks} | {pct:5.1f}% | {left} left] "
                f"{tex_path.name} [{b.section}] chunk {ci}/{len(chunks)} "
                f"({word_count(chunk)} words)..."
            )
            while True:
                try:
                    humanized = humanize_via_browser(
                        driver,
                        chunk,
                        args.input_sel,
                        args.button_sel,
                        args.output_sel,
                    )
                    break
                except Exception as exc:
                    print(f"  [PAUSE] {exc}")
                    ans = input(
                        "  Resolve in browser and press Enter to retry (or 's' to skip chunk): "
                    ).strip().lower()
                    if ans == "s":
                        humanized = chunk
                        break

            chunks_cache[key] = humanized
            save_progress(state_path, progress)
            out_chunks.append(humanized)
            time.sleep(args.delay)

        joined = " ".join(out_chunks)
        restored, missing = restore_inline(joined, tokens)
        if missing:
            print(
                f"  [WARN] {tex_path.name} L{b.start_line + 1}: "
                f"{len(missing)} token(s) dropped by humanizer, keeping original block."
            )
            continue

        replacements.append((b.start_line, b.end_line, f"{b.prefix}{restored}"))
        updated_blocks += 1

    if not dry_run and replacements:
        bak = tex_path.with_suffix(".tex.bak")
        if not bak.exists():
            shutil.copy2(tex_path, bak)
        for start, end, new_line in reversed(replacements):
            lines[start:end] = [new_line]
        tex_path.write_text("\n".join(lines) + "\n", encoding="utf-8")
        if tex_path.name not in completed_files:
            completed_files.append(tex_path.name)
            save_progress(state_path, progress)
    elif not dry_run and file_total_chunks > 0:
        if tex_path.name not in completed_files:
            completed_files.append(tex_path.name)
            save_progress(state_path, progress)

    return len(blocks), total_chunks


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Humanize LaTeX report sections in <=200-word chunks."
    )
    parser.add_argument(
        "--path",
        type=Path,
        default=DEFAULT_CHAPTERS_DIR,
        help="Target .tex file or chapters directory.",
    )
    parser.add_argument("--url", default=DEFAULT_URL, help="Humanizer website URL.")
    parser.add_argument(
        "--max-words",
        type=int,
        default=140,
        help="Max words per chunk (default 140, safely below 200-word site cap).",
    )
    parser.add_argument(
        "--min-words",
        type=int,
        default=35,
        help="Skip blocks shorter than this many words (default 35).",
    )
    parser.add_argument(
        "--browser", choices=("edge", "chrome"), default="edge", help="Browser to open."
    )
    parser.add_argument("--input-sel", default=None, help="Optional CSS selector for input.")
    parser.add_argument("--button-sel", default=None, help="Optional CSS selector for submit button.")
    parser.add_argument("--output-sel", default=None, help="Optional CSS selector for output.")
    parser.add_argument("--delay", type=float, default=1.5, help="Seconds between requests.")
    parser.add_argument("--all-files", action="store_true", help="Include frontmatter/appendices.")
    parser.add_argument("--dry-run", action="store_true", help="Only print extracted chunks.")
    parser.add_argument("--no-resume", action="store_true", help="Ignore saved progress.")
    args = parser.parse_args()

    files = resolve_targets(args.path, args.all_files)
    if not files:
        print(f"No .tex files found at: {args.path}")
        sys.exit(1)

    progress = load_progress(DEFAULT_STATE_FILE)
    driver = None
    if not args.dry_run:
        driver = launch_browser(args.browser, DEFAULT_PROFILE_DIR)
        driver.get(args.url)
        print("=" * 60)
        print("Browser opened to:", args.url)
        print("Complete any Cloudflare/Turnstile or login check in the browser window.")
        input("Press Enter here once the humanizer input box is ready...")
        print("=" * 60)

    try:
        grand_blocks = 0
        grand_chunks = 0
        for f in files:
            print(f"\n=== {f.name} ===")
            nb, nc = process_file(
                f,
                args.max_words,
                args.dry_run,
                driver,
                progress,
                DEFAULT_STATE_FILE,
                args,
            )
            grand_blocks += nb
            grand_chunks += nc
        print(f"\nDone: {len(files)} file(s), {grand_blocks} prose block(s), {grand_chunks} chunk(s).")
    finally:
        if driver is not None:
            try:
                driver.quit()
            except Exception:
                pass


if __name__ == "__main__":
    main()
