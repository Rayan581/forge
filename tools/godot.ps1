param(
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$GodotArgs
)

# Use the _console.exe binary on Windows so stdout/print() messages appear in the terminal
$GodotExe = "X:\Softwares\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe"

if (-not (Test-Path $GodotExe)) {
    # Fallback to the GUI binary if console binary is missing
    $GodotExe = "X:\Softwares\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64.exe"
}

if (-not (Test-Path $GodotExe)) {
    Write-Host "Godot executable not found: $GodotExe" -ForegroundColor Red
    exit 1
}

& $GodotExe @GodotArgs
exit $LASTEXITCODE
