"""Pack the Windows skill from allowlisted files and immutable Git blobs."""
import argparse
import hashlib
import io
from pathlib import Path
import subprocess
import zipfile

ROOT = Path(__file__).resolve().parents[1]
REV = "7fa68b67d82e9ae4fb3fcef22f9a70fa043a11f4"
NAME = "codex-browser-setup"
SKILLS = [
    "ai-workflow/browser-testing-with-devtools",
    "engineering-workflow-automation/agent-browser",
    "engineering-workflow-automation/playwright",
    "engineering-workflow-automation/playwright-pro",
    "developer-engineering/webapp-testing",
]
FILES = [
    "SKILL.md", "agents/openai.yaml", "Install.cmd", "Verify.cmd",
    "Restore.cmd", "Configure-API.cmd", "scripts/network.ps1", "scripts/provider.ps1",
    "scripts/token.ps1", "scripts/cli/package.json", "scripts/cli/package-lock.json",
    "scripts/setup.ps1", "scripts/permissions.mjs", "scripts/verify.mjs", "scripts/package.json",
    "scripts/package-lock.json",
]


def archive(files):
    stream = io.BytesIO()
    with zipfile.ZipFile(stream, "w") as z:
        for name, data in sorted(files.items()):
            z.writestr(zipfile.ZipInfo(name), data, compress_type=zipfile.ZIP_DEFLATED)
    return stream.getvalue()


def build(repo):
    def git(*args):
        return subprocess.check_output(["git", "-C", str(repo), *args])

    files = {f: (ROOT / "skills" / NAME / f).read_bytes() for f in FILES}
    files["scripts/install-codex.ps1"] = (ROOT / "install-codex.ps1").read_bytes()
    files["SkyAI.md"] = (ROOT / "docs/skyai.md").read_bytes()
    files["START.md"] = (ROOT / "docs/browser-kit.md").read_bytes()
    files["assets/LICENSE.txt"] = (ROOT / "LICENSE").read_bytes()
    files["assets/skills-license.txt"] = git("show", REV + ":LICENSE")
    files["assets/source.txt"] = (
        "https://github.com/seaworld008/Commonly-used-high-value-skills/tree/"
        + REV + "/skills/\n" + "\n".join(SKILLS) + "\n"
    ).encode()
    payload = {}
    for path in SKILLS:
        prefix = "skills/" + path + "/"
        for entry in git("ls-tree", "-r", REV, "--", prefix).decode().splitlines():
            meta, filename = entry.split("\t", 1)
            mode, kind, blob = meta.split()
            if kind != "blob" or mode not in ("100644", "100755") or not filename.startswith(prefix):
                raise ValueError(entry)
            relative = path.split("/")[-1] + "/" + filename.removeprefix(prefix)
            payload[relative] = git("cat-file", "blob", blob)
        if path.split("/")[-1] + "/SKILL.md" not in payload:
            raise ValueError(path)
    files["assets/browser-skills.zip"] = archive(payload)
    files["VERSION"] = (ROOT / "VERSION").read_bytes()
    for name in files:
        if name.endswith((".ps1", ".cmd")):
            files[name] = files[name].replace(b"\r\n", b"\n").replace(b"\n", b"\r\n")
        elif not name.endswith(".zip"):
            files[name] = files[name].replace(b"\r\n", b"\n")
    files["manifest.sha256"] = "".join(
        hashlib.sha256(data).hexdigest() + "  " + name + "\n"
        for name, data in sorted(files.items())
    ).encode()
    return archive({NAME + "/" + k: v for k, v in files.items()})


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--skills-repo", type=Path,
                        default=ROOT.parent / "Commonly-used-high-value-skills")
    args = parser.parse_args()
    data = build(args.skills_repo)
    target = ROOT / "dist" / "Codex-Browser-Windows.zip"
    target.parent.mkdir(exist_ok=True)
    target.write_bytes(data)
    digest = hashlib.sha256(data).hexdigest()
    target.with_suffix(".zip.sha256").write_bytes((digest + "  " + target.name + "\n").encode())
    print(target, digest)
