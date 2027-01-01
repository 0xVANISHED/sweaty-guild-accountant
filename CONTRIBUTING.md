# Tests and releases

## Tests

They run the addons in Lua 5.1 against a fake game.

```
pip install lupa
python accountant/tests/run.py
python goals/tests/run.py
```

`python accountant/tests/helper.py` tests the auction data helper. It needs PowerShell 7.

## Release

1. Write what's new in `accountant/releases/v1.2.3.md` or `goals/releases/v1.2.3.md`.
2. Run Actions > release > Run workflow.

It runs the tests, makes the tags and puts both addons on GitHub releases. Only the ones with a new version go on CurseForge.

If CurseForge failed, run Actions > curseforge > Run workflow and pick the addon. It never uploads a version twice.

CurseForge needs the repo secret `CF_API_KEY` and the project number in the addon's `.toc`.
