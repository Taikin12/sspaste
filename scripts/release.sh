#!/usr/bin/env bash
# Release SS Paste to GitHub, Modrinth and CurseForge in one step.
#
# Usage:
#   scripts/release.sh <version> "<changelog markdown>"
#
# Example:
#   scripts/release.sh 3.6.0 "- Fixed paste insertion\n- Added option X"
#
# What it does:
#   1. bumps gradle.properties, builds, commits and tags v<version>, pushes
#   2. waits for the GitHub Actions release workflow and downloads the jar
#   3. uploads that exact jar to Modrinth (listed) and CurseForge
#   4. updates the /dl/ download mirror
#
# Configuration lives in ~/.config/sspaste/release.env
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="${SSPASTE_RELEASE_ENV:-$HOME/.config/sspaste/release.env}"

die() { echo "error: $*" >&2; exit 1; }

[ $# -eq 2 ] || die 'usage: scripts/release.sh <version> "<changelog>"'
VERSION="$1"
CHANGELOG="$2"
TAG="v$VERSION"

[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$ ]] || die "not a version: $VERSION"
[ -f "$ENV_FILE" ] || die "missing $ENV_FILE"
# shellcheck source=/dev/null
source "$ENV_FILE"

# Child python processes read these from the environment.
export MODRINTH_TOKEN_FILE MODRINTH_PROJECT MR_REQUIRED MR_OPTIONAL
export CF_TOKEN CF_PROJECT_ID CF_GAME_VERSION_IDS CF_GAME_VERSION_NAMES CF_REQUIRED CF_OPTIONAL


cd "$ROOT"

[ -z "$(git status --porcelain)" ] || die "working tree is dirty; commit or stash first"
git rev-parse -q --verify "refs/tags/$TAG" >/dev/null && die "tag $TAG already exists"
CURRENT_BRANCH="$(git rev-parse --abbrev-ref HEAD)"
[ "$CURRENT_BRANCH" = main ] || die "must be on main (currently $CURRENT_BRANCH)"

echo "==> building $VERSION"
sed -i "s/^version=.*/version=$VERSION/" gradle.properties
JAVA_HOME="${JAVA_HOME:-$HOME/.local/opt/jdk-25}" ./gradlew build --no-daemon -q
JAR="$ROOT/build/libs/sspaste-$VERSION.jar"
SOURCES="$ROOT/build/libs/sspaste-$VERSION-sources.jar"
[ -f "$JAR" ] || die "build produced no $JAR"

echo "==> committing and tagging $TAG"
git add -A
git commit -q -m "SS Paste $VERSION"
git tag "$TAG"
git push -q origin main
git push -q origin "$TAG"

echo "==> waiting for the GitHub release workflow"
export PATH="$HOME/.local/bin:$PATH"
RUN_ID=""
for _ in $(seq 1 40); do
	RUN_ID="$(gh run list -R Taikin12/sspaste --workflow release.yml --limit 5 \
		--json databaseId,headBranch --jq "[.[] | select(.headBranch==\"$TAG\")][0].databaseId" 2>/dev/null || true)"
	[ -n "$RUN_ID" ] && [ "$RUN_ID" != null ] && break
	sleep 10
done
[ -n "$RUN_ID" ] && [ "$RUN_ID" != null ] || die "release workflow did not start"

for _ in $(seq 1 60); do
	STATUS="$(gh run view "$RUN_ID" -R Taikin12/sspaste --json status,conclusion --jq '.status+"/"+(.conclusion//"-")')"
	[ "${STATUS%%/*}" = completed ] && break
	sleep 15
done
case "$STATUS" in
completed/success) ;;
*)
	echo "workflow $STATUS; retrying once (Maven Central rate limits are common)" >&2
	gh run rerun "$RUN_ID" -R Taikin12/sspaste --failed >/dev/null || true
	for _ in $(seq 1 60); do
		STATUS="$(gh run view "$RUN_ID" -R Taikin12/sspaste --json status,conclusion --jq '.status+"/"+(.conclusion//"-")')"
		[ "${STATUS%%/*}" = completed ] && break
		sleep 15
	done
	[ "$STATUS" = completed/success ] || die "release workflow failed ($STATUS)"
	;;
esac

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
echo "==> downloading the released jar"
curl -fsSL -o "$WORK/sspaste-$VERSION.jar" \
	"https://github.com/Taikin12/sspaste/releases/download/$TAG/sspaste-$VERSION.jar"

echo "==> Modrinth"
python3 - "$WORK" "$VERSION" "$CHANGELOG" "$MODRINTH_PROJECT" "$MR_REQUIRED" "$MR_OPTIONAL" <<'PY'
import json, os, subprocess, sys, urllib.request

work, version, changelog, project = sys.argv[1:5]
required, optional = sys.argv[5], sys.argv[6]
jar = os.path.join(work, f"sspaste-{version}.jar")

deps = [{"project_id": p, "dependency_type": "required"} for p in required.split(",") if p]
deps += [{"project_id": p, "dependency_type": "optional"} for p in optional.split(",") if p]
data = {
    "name": f"SS Paste {version}",
    "version_number": version,
    "changelog": changelog,
    "game_versions": ["26.3"],
    "version_type": "release",
    "loaders": ["fabric", "quilt"],
    "featured": False,
    "environment": "client_only",
    "dependencies": deps,
    "file_parts": ["file"],
    "primary_file": "file",
    "project_id": project,
}
token = open(os.environ["MODRINTH_TOKEN_FILE"]).read().strip()
boundary = "----sspaste-release"
body = bytearray()
def part(name, filename, content_type, payload):
    body.extend(f"--{boundary}\r\n".encode())
    disp = f'form-data; name="{name}"'
    if filename:
        disp += f'; filename="{filename}"'
    body.extend(f"Content-Disposition: {disp}\r\n".encode())
    if content_type:
        body.extend(f"Content-Type: {content_type}\r\n".encode())
    body.extend(b"\r\n")
    body.extend(payload)
    body.extend(b"\r\n")
part("data", None, "application/json", json.dumps(data).encode())
part("file", os.path.basename(jar), "application/java-archive", open(jar, "rb").read())
body.extend(f"--{boundary}--\r\n".encode())
req = urllib.request.Request(
    "https://api.modrinth.com/v2/version",
    data=bytes(body),
    method="POST",
    headers={
        "Authorization": token,
        "Content-Type": f"multipart/form-data; boundary={boundary}",
        "User-Agent": "sspaste-release-script/1.0",
    },
)
try:
    with urllib.request.urlopen(req, timeout=300) as response:
        created = json.load(response)
except urllib.error.HTTPError as error:
    sys.exit("Modrinth upload failed: %s %s" % (error.code, error.read().decode()))
print("  version", created["id"], created["version_number"], created["status"])
PY

echo "==> CurseForge"
python3 - "$WORK" "$VERSION" "$CHANGELOG" <<'PY'
import json, os, sys, urllib.parse, urllib.request

work, version, changelog = sys.argv[1:4]
jar = os.path.join(work, f"sspaste-{version}.jar")
token = os.environ["CF_TOKEN"]
project = os.environ["CF_PROJECT_ID"]
game_versions = [int(v) for v in os.environ["CF_GAME_VERSION_IDS"].split(",") if v]
game_names = [n for n in os.environ["CF_GAME_VERSION_NAMES"].split(",") if n]
required = [s for s in os.environ.get("CF_REQUIRED", "").split(",") if s]
optional = [s for s in os.environ.get("CF_OPTIONAL", "").split(",") if s]

base = "https://minecraft.curseforge.com"

def multipart(fields, files):
    boundary = "----sspaste-release"
    body = bytearray()
    for name, value in fields.items():
        body.extend(f"--{boundary}\r\n".encode())
        body.extend(f'Content-Disposition: form-data; name="{name}"\r\n\r\n'.encode())
        body.extend(value.encode())
        body.extend(b"\r\n")
    for name, filename, content_type, payload in files:
        body.extend(f"--{boundary}\r\n".encode())
        body.extend(
            f'Content-Disposition: form-data; name="{name}"; filename="{filename}"\r\n'.encode()
        )
        body.extend(f"Content-Type: {content_type}\r\n\r\n".encode())
        body.extend(payload)
        body.extend(b"\r\n")
    body.extend(f"--{boundary}--\r\n".encode())
    return bytes(body), f"multipart/form-data; boundary={boundary}"

def post(path, fields, files):
    payload, content_type = multipart(fields, files)
    request = urllib.request.Request(
        base + path,
        data=payload,
        method="POST",
        headers={
            "X-Api-Token": token,
            "Accept": "application/json",
            "Content-Type": content_type,
        },
    )
    try:
        with urllib.request.urlopen(request, timeout=600) as response:
            return json.load(response)
    except urllib.error.HTTPError as error:
        sys.exit("CurseForge request failed: %s %s" % (error.code, error.read().decode()))

metadata = {
    "changelog": changelog,
    "changelogType": "markdown",
    "displayName": f"SS Paste {version}",
    "releaseType": "release",
    "gameVersions": game_versions,
    "gameVersionNames": game_names,
}
uploaded = post(
    f"/api/projects/{project}/upload-file",
    {"metadata": json.dumps(metadata)},
    [("file", os.path.basename(jar), "application/java-archive", open(jar, "rb").read())],
)
file_id = uploaded["id"]
print("  file", file_id)

relations = [{"slug": s, "type": "requiredDependency"} for s in required]
relations += [{"slug": s, "type": "optionalDependency"} for s in optional]
if relations:
    post(
        f"/api/projects/{project}/update-file",
        {"metadata": json.dumps({"fileID": file_id, "relations": {"projects": relations}})},
        [],
    )
    print("  dependencies set")
PY

echo "==> updating the /dl/ mirror"
if [ -n "${DOWNLOADS_DIR:-}" ] && [ -d "$DOWNLOADS_DIR" ]; then
	cp "$WORK/sspaste-$VERSION.jar" "$DOWNLOADS_DIR/sspaste-$VERSION.jar"
	( cd "$DOWNLOADS_DIR" && sha256sum "sspaste-$VERSION.jar" > "sspaste-$VERSION.jar.sha256" )
	for old in "$DOWNLOADS_DIR"/sspaste-*.jar; do
		[ "$(basename "$old")" = "sspaste-$VERSION.jar" ] && continue
		rm -f "$old" "$old.sha256"
	done
	echo "  mirror now serves sspaste-$VERSION.jar"
fi

echo
echo "Released SS Paste $VERSION"
echo "  GitHub:    https://github.com/Taikin12/sspaste/releases/tag/$TAG"
echo "  Modrinth:  https://modrinth.com/mod/sspaste/version/$VERSION"
echo "  CurseForge: https://www.curseforge.com/minecraft/mc-mods/ss-paste/files"
