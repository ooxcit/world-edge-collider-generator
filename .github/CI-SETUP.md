# CI setup

- `.github/` is not part of the published package: no changelog entry or version bump for CI changes.

## Banned API check

`.github/workflows/banned-api.yml` runs `.github/banned-api-check.sh` on every push and PR to `master`: plain bash
on ubuntu-latest, no Unity, no secrets, a few seconds. It scans the runtime C# (Samples~ included, since samples
ship to games) for the APIs `Coding.md` bans: `Camera.main`, `Resources.Load*`, `GameObject.Find`,
`Find(GameObject(s))WithTag`, `FindObject(s)OfType`, `FindObjectsByType` / `FindFirstObjectByType` /
`FindAnyObjectByType`, and `Debug.Log*` outside `#if UNITY_EDITOR`. It skips `Editor/` and `Tests/` folders,
Editor-only asmdefs, comments and `#if UNITY_EDITOR` blocks. `enum.ToString()` is not checked: grep can't tell an
enum from any other type.

A hit fails the check unless `.github/banned-api-allow.txt` lists it, one `path/to/File.cs: API  # reason` per
line (file + API, no line numbers, so edits don't break it). `TODO: violation, fix later` marks a known violation;
remove the line once it is fixed (the script warns about entries that no longer match). Run it locally with
`bash .github/banned-api-check.sh`. The script is the same in every Oox package repo: change it in all of them.
