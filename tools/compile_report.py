import argparse
import os
import shutil
import subprocess
import sys
import time

DEFAULT_OUTPUT_NAME = (
    "FORGE__Personalized_Procedural_Content_Generation_via_Reinforcement_Learning.pdf"
)


def clean_path_input(raw: str) -> str:
    """Strip whitespace, matching quotes, and PowerShell drag-and-drop '& ' prefix."""
    text = raw.strip()
    if text.startswith("& "):
        text = text[2:].strip()
    if len(text) >= 2 and text[0] == text[-1] and text[0] in ('"', "'"):
        text = text[1:-1].strip()
    return os.path.abspath(os.path.expanduser(text)) if text else ""


def resolve_source(arg_src: str | None, default_dir: str) -> tuple[str, str]:
    """Return (report_dir, tex_filename) from CLI arg or interactive drag-and-drop prompt."""
    raw = arg_src
    if raw is None:
        raw = input(
            f"Drag and drop the LaTeX folder (or .tex file) here\n"
            f"  [Enter for default: {default_dir}]: "
        )
    path = clean_path_input(raw) or default_dir

    if os.path.isfile(path):
        return os.path.dirname(path), os.path.basename(path)
    return path, "main.tex"


def resolve_destination(arg_dest: str | None, report_dir: str) -> str:
    """Return full destination .pdf path from CLI arg or interactive prompt."""
    default_dir = os.path.dirname(report_dir)
    default_pdf = os.path.join(default_dir, DEFAULT_OUTPUT_NAME)

    raw = arg_dest
    if raw is None:
        raw = input(
            f"Enter or drag-and-drop destination folder or .pdf path\n"
            f"  [Enter for default: {default_pdf}]: "
        )
    path = clean_path_input(raw)
    if not path:
        return default_pdf

    if path.lower().endswith(".pdf"):
        return path
    return os.path.join(path, DEFAULT_OUTPUT_NAME)


def main():
    parser = argparse.ArgumentParser(
        description="Compile a LaTeX report folder with Tectonic."
    )
    parser.add_argument(
        "source",
        nargs="?",
        default=None,
        help="Path to the LaTeX folder (or .tex file). Supports drag-and-drop.",
    )
    parser.add_argument(
        "destination",
        nargs="?",
        default=None,
        help="Destination folder or output .pdf path.",
    )
    args = parser.parse_args()

    tools_dir = os.path.dirname(os.path.abspath(__file__))
    root_dir = os.path.dirname(tools_dir)
    default_report_dir = os.path.join(root_dir, "docs", "reports", "mid_report", "latex")
    tectonic_exe = os.path.join(tools_dir, "bin", "tectonic.exe")

    if not os.path.exists(tectonic_exe):
        print(f"[ERROR] Tectonic compiler not found at: {tectonic_exe}")
        sys.exit(1)

    report_dir, tex_file = resolve_source(args.source, default_report_dir)
    if not os.path.isdir(report_dir):
        print(f"[ERROR] Report directory not found at: {report_dir}")
        sys.exit(1)

    tex_path = os.path.join(report_dir, tex_file)
    if not os.path.isfile(tex_path):
        print(f"[ERROR] LaTeX entry file not found at: {tex_path}")
        sys.exit(1)

    dest_pdf = resolve_destination(args.destination, report_dir)

    print("=" * 60)
    print("Project FORGE — Local LaTeX Compilation Engine")
    print("=" * 60)
    print(f"Source Folder:    {report_dir}")
    print(f"Entry File:       {tex_file}")
    print(f"Destination PDF:  {dest_pdf}")
    print(f"Compiler:         {tectonic_exe}")
    print(f"Building {tex_file}...")
    start_time = time.time()

    cmd = [tectonic_exe, tex_file]
    result = subprocess.run(cmd, cwd=report_dir)

    elapsed = time.time() - start_time

    built_pdf = os.path.join(report_dir, os.path.splitext(tex_file)[0] + ".pdf")

    if result.returncode == 0 and os.path.exists(built_pdf):
        dest_parent = os.path.dirname(dest_pdf)
        if dest_parent:
            os.makedirs(dest_parent, exist_ok=True)
        shutil.copy2(built_pdf, dest_pdf)
        size_mb = os.path.getsize(dest_pdf) / (1024 * 1024)
        print("=" * 60)
        print(f"[SUCCESS] Compilation finished in {elapsed:.2f} seconds!")
        print(f"Output PDF: {dest_pdf}")
        print(f"File Size:  {size_mb:.2f} MB")
        print("=" * 60)
    else:
        print("=" * 60)
        print(f"[FAILURE] Compilation failed with exit code {result.returncode}")
        print("=" * 60)
        sys.exit(result.returncode)


if __name__ == "__main__":
    main()
