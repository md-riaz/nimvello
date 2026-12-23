#!/usr/bin/env python3
"""Stage publishable Nimvello packages in a new directory without uploading."""

import argparse
import re
import shutil
import subprocess
from graphlib import TopologicalSorter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
REPOSITORY = "https://github.com/md-riaz/nimvello"
SITE = "https://md-riaz.github.io/nimvello/"
PACKAGE_FILES = {"README.md", "CHANGELOG.md", "LICENSE", "components.json"}
PACKAGE_DIRS = {"lib", "bin", "example", "android", "ios", "linux", "macos", "web", "windows"}
SIBLING = re.compile(r"^  (nimvello\w*):\n    path: \.\./(nimvello\w*)\n", re.M)
CLI_SOURCE = ROOT / "packages/nimvello_cli/lib/nimvello_cli.dart"
RELATIVE_LINK = re.compile(r"(\]\()((?:\.\./)+[^)]+)(\))")


def tracked_package_files():
    output = subprocess.check_output(
        ["git", "ls-files", "-z", "--", "packages"], cwd=ROOT
    )
    return [Path(name) for name in output.decode().split("\0") if name]


def field(manifest, key):
    match = re.search(rf"^{key}:\s*([^\s]+)$", manifest, re.M)
    if match is None:
        raise ValueError(f"Missing {key} in {manifest.splitlines()[0]}")
    return match[1]


def release_info():
    """The shared version and the packages that stay off pub.dev, from the CLI."""
    source = CLI_SOURCE.read_text(encoding="utf-8")
    version = re.search(r"nimvelloCliVersion = '([^']+)'", source)
    held_back = re.search(r"nimvelloUnpublishedPackages = \{([^}]*)\}", source)
    if version is None or held_back is None:
        raise ValueError(f"No version or unpublished packages in {CLI_SOURCE}")
    return version[1], set(re.findall(r"'(\w+)'", held_back[1]))


def staged_manifest(source, versions):
    name = field(source, "name")
    dependencies = set()

    def use_hosted(match):
        dependency, directory = match.groups()
        if dependency != directory or dependency not in versions:
            raise ValueError(f"{name}: unexpected local dependency {match[0].strip()}")
        dependencies.add(dependency)
        return f"  {dependency}: ^{versions[dependency]}\n"

    source = SIBLING.sub(use_hosted, source)
    source = re.sub(r"^(?:publish_to|homepage|repository|issue_tracker):[^\n]*\n", "", source, flags=re.M)
    if name in {"nimvello_db", "nimvello_offline"}:
        source = source.split("\n# A real app depending on ", 1)[0]
    if re.search(r"^ {4,}(?:path|git):|^dependency_overrides:", source, re.M):
        raise ValueError(f"{name}: release manifest uses a local dependency or override")
    metadata = (
        f"homepage: {SITE}\n"
        f"repository: {REPOSITORY}/tree/main/packages/{name}\n"
        f"issue_tracker: {REPOSITORY}/issues\n"
    )
    source = re.sub(r"^version: [^\n]+\n", lambda match: match[0] + metadata, source, count=1, flags=re.M)
    return source.rstrip() + "\n", dependencies


def rewrite_readme_links(path, text):
    def hosted_link(match):
        prefix, link, suffix = match.groups()
        target, separator, anchor = link.partition("#")
        relative = (ROOT / path.parent / target).resolve().relative_to(ROOT)
        return f"{prefix}{REPOSITORY}/blob/main/{relative.as_posix()}{separator}{anchor}{suffix}"

    return RELATIVE_LINK.sub(hosted_link, text)


def stage(output):
    files = tracked_package_files()
    manifests = {
        path.parent.name: (ROOT / path).read_text(encoding="utf-8")
        for path in files
        if len(path.parts) == 3 and path.name == "pubspec.yaml"
    }
    if not manifests:
        raise ValueError("No tracked package manifests")
    versions = {name: field(manifest, "version") for name, manifest in manifests.items()}
    release, held_back = release_info()
    for name, version in versions.items():
        if version != release:
            raise ValueError(f"{name}: version {version}, but the CLI has {release}")
    if unknown := held_back - set(manifests):
        raise ValueError(f"Unknown unpublished packages: {sorted(unknown)}")
    staged = {}
    graph = TopologicalSorter()
    for name, manifest in sorted(manifests.items()):
        if field(manifest, "name") != name:
            raise ValueError(f"{name}: package and directory names differ")
        if name in held_back:
            continue
        staged[name], dependencies = staged_manifest(manifest, versions)
        if blocked := dependencies & held_back:
            raise ValueError(f"{name}: needs unpublished {sorted(blocked)}")
        graph.add(name, *sorted(dependencies))
    # The CLI generates hosted apps and installs the official packages.
    graph.add("nimvello_cli", *sorted(set(staged) - {"nimvello_cli"}))
    order = tuple(graph.static_order())

    output.mkdir(parents=True)
    for path in files:
        _, package, *parts = path.parts
        if package not in staged or not parts:
            continue
        if parts[0] not in PACKAGE_DIRS | PACKAGE_FILES:
            continue
        target = output.joinpath(package, *parts)
        target.parent.mkdir(parents=True, exist_ok=True)
        if parts == ["README.md"]:
            readme = (ROOT / path).read_text(encoding="utf-8")
            target.write_text(rewrite_readme_links(path, readme), encoding="utf-8")
        else:
            shutil.copyfile(ROOT / path, target)

    guides = subprocess.check_output(
        ["git", "ls-files", "-z", "--", "docs/*.md"], cwd=ROOT
    )
    for guide in filter(None, guides.decode().split("\0")):
        path = Path(guide)
        target = output / "nimvello_cli" / "doc" / path.relative_to("docs")
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(ROOT / path, target)

    commands = []
    for name in order:
        target = output / name
        (target / "pubspec.yaml").write_text(staged[name], encoding="utf-8")
        if not (target / "LICENSE").exists():
            shutil.copyfile(ROOT / "LICENSE", target / "LICENSE")
        if not (target / "CHANGELOG.md").exists():
            (target / "CHANGELOG.md").write_text(
                f"## {versions[name]}\n\n- Initial pub.dev release of `{name}`.\n",
                encoding="utf-8",
            )
        tool = "flutter" if "    sdk: flutter\n" in staged[name] else "dart"
        commands.append(f"{name}\t{tool} pub publish")
    (output / "publish-order.txt").write_text("\n".join(commands) + "\n", encoding="utf-8")
    print(f"Staged {len(order)} packages in {output}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="A directory that does not exist yet")
    args = parser.parse_args()
    try:
        stage(args.output.resolve())
    except (OSError, ValueError) as error:
        parser.exit(1, f"{error}\n")
