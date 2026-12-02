#!/usr/bin/env bash
# Release SS Paste for ONE Minecraft version branch.
#
# Usage:
#   scripts/release.sh <version> "<changelog markdown>"
#
# Run this from the `26.3` or `1.21.1` branch (the branch name is the MC
# version). It builds that branch's Fabric and NeoForge jars on CI and
# publishes both under the same version number:
#   - GitHub release tag:   v<version>-mc<mc>   (both jars attached)
#   - Modrinth: one version per loader (fabric/quilt, neoforge), same
#     version_number, so they group together on the project page
#   - CurseForge: one file per loader, same display version
#   - /dl/ mirror: both jars
#
# Release both branches (26.3 and 1.21.1) with the same <version> to publish
# one "version" that covers all supported MC versions and loaders.
#
# Set SSPASTE_DRY_RUN=1 to print the plan without pushing or uploading.
#
# Configuration lives in ~/.config/sspaste/release.env
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="${SSPASTE_RELEASE_ENV:-$HOME/.config/sspaste/release.env}"

die() { echo "error: $*" >&2; exit 1; }

[ $# -eq 2 ] || die 'usage: scripts/release.sh <version> "<changelog>"'
VERSION="$1"
CHANGELOG="$2"

[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$ ]] || die "not a version: $VERSION"
[ -f "$ENV_FILE" ] || die "missing $ENV_FILE"
# shellcheck source=/dev/null
source "$ENV_FILE"

# Child python processes read these from the environment.
export MODRINTH_TOKEN_FILE MODRINTH_PROJECT MR_REQUIRED MR_OPTIONAL
export CF_TOKEN CF_PROJECT_ID CF_REQUIRED CF_OPTIONAL

cd "$ROOT"

BRANCH="$(git rev-parse --abbrev-ref HEAD)"
case "$BRANCH" in
	26.3)   MC="26.3";   CF_MC_ID=17045; CF_MC_NAME="26.3" ;;
	1.21.1) MC="1.21.1"; CF_MC_ID=11779; CF_MC_NAME="1.21.1" ;;
	*) die "run from an MC-version branch (26.3 or 1.21.1); currently $BRANCH" ;;
esac
# CurseForge loader / client ids are stable across MC versions.
CF_CLIENT_ID=9638
CF_FABRIC_ID=7499
CF_QUILT_ID=9153
CF_NEOFORGE_ID=10150
TAG="v$VERSION-mc$MC"
git rev-parse -q --verify "refs/tags/$TAG" >/dev/null && die "tag $TAG already exists"

FABRIC_CF_IDS="$CF_MC_ID,$CF_CLIENT_ID,$CF_FABRIC_ID,$CF_QUILT_ID"
FABRIC_CF_NAMES="$CF_MC_NAME,Client,Fabric,Quilt"
NEOFORGE_CF_IDS="$CF_MC_ID,$CF_CLIENT_ID,$CF_NEOFORGE_ID"
NEOFORGE_CF_NAMES="$CF_MC_NAME,Client,NeoForge"

if [ "${SSPASTE_DRY_RUN:-0}" = "1" ]; then
	echo "DRY RUN"
	echo "  version : $VERSION"
	echo "  branch  : $BRANCH   (MC $MC)"
	echo "  tag     : $TAG"
	echo "  fabric  -> Modrinth loaders=[fabric,quilt] game_versions=[$MC]"
	echo "             CurseForge ids=[$FABRIC_CF_IDS] names=[$FABRIC_CF_NAMES]"
	echo "  neoforge-> Modrinth loaders=[neoforge]      game_versions=[$MC]"
	echo "             CurseForge ids=[$NEOFORGE_CF_IDS] names=[$NEOFORGE_CF_NAMES]"
	exit 0
fi

[ -z "$(git status --porcelain)" ] || die "working tree is dirty; commit or stash first"

echo "==> bumping version to $VERSION on $BRANCH"
sed -i "s/^mod_version=.*/mod_version=$VERSION/" gradle.properties
git add -A
git commit -q -m "SS Paste $VERSION"
git tag "$TAG"
git push -q origin "$BRANCH"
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

STATUS=""
for _ in $(seq 1 80); do
	STATUS="$(gh run view "$RUN_ID" -R Taikin12/sspaste --json status,conclusion --jq '.status+"/"+(.conclusion//"-")')"
	[ "${STATUS%%/*}" = completed ] && break
	sleep 15
done
case "$STATUS" in
completed/success) ;;
*)
	echo "workflow $STATUS; retrying once (Maven Central rate limits are common)" >&2
	gh run rerun "$RUN_ID" -R Taikin12/sspaste --failed >/dev/null || true
	for _ in $(seq 1 80); do
		STATUS="$(gh run view "$RUN_ID" -R Taikin12/sspaste --json status,conclusion --jq '.status+"/"+(.conclusion//"-")')"
		[ "${STATUS%%/*}" = completed ] && break
		sleep 15
	done
	[ "$STATUS" = completed/success ] || die "release workflow failed ($STATUS)"
	;;
esac

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
echo "==> downloading the released jars"
gh release download "$TAG" -R Taikin12/sspaste -D "$WORK"
FABRIC_JAR="$(find "$WORK" -maxdepth 1 -name '*fabric*.jar' | head -1)"
NEOFORGE_JAR="$(find "$WORK" -maxdepth 1 -name '*neoforge*.jar' | head -1)"
[ -n "$FABRIC_JAR" ] || die "no fabric jar in release $TAG"
[ -n "$NEOFORGE_JAR" ] || die "no neoforge jar in release $TAG"

upload_modrinth() {
	local jar="$1" loaders="$2"
	echo "==> Modrinth ($loaders)"
	python3 - "$jar" "$VERSION" "$CHANGELOG" "$MODRINTH_PROJECT" "$MR_REQUIRED" "$MR_OPTIONAL" "$MC" "$loaders" <<'PY'
import json, os, sys, uuid, urllib.request, urllib.error

jar, version, changelog, project, required, optional, mc, loaders = sys.argv[1:9]
deps = [{"project_id": p, "dependency_type": "required"} for p in required.split(",") if p]
deps += [{"project_id": p, "dependency_type": "optional"} for p in optional.split(",") if p]
data = {
    "name": f"SS Paste {version} ({mc})",
    "version_number": version,
    "changelog": changelog,
    "game_versions": [mc],
    "version_type": "release",
    "loaders": [l for l in loaders.split(",") if l],
    "featured": False,
    "environment": "client_only",
    "dependencies": deps,
    "file_parts": ["file"],
    "primary_file": "file",
    "project_id": project,
}
token = open(os.environ["MODRINTH_TOKEN_FILE"]).read().strip()
boundary = "----sspaste-" + uuid.uuid4().hex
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
        "User-Agent": "sspaste-release-script/2.0",
    },
)
try:
    with urllib.request.urlopen(req, timeout=300) as response:
        created = json.load(response)
except urllib.error.HTTPError as error:
    sys.exit("Modrinth upload failed: %s %s" % (error.code, error.read().decode()))
print("  version", created["id"], created["version_number"], created["loaders"])
PY
}

upload_curseforge() {
	local jar="$1" ids="$2" names="$3"
	echo "==> CurseForge (ids=$ids)"
	CF_IDS="$ids" CF_NAMES="$names" python3 - "$jar" "$VERSION" "$CHANGELOG" <<'PY'
import json, os, sys, urllib.parse, urllib.request, urllib.error

jar, version, changelog = sys.argv[1:4]
token = os.environ["CF_TOKEN"]
project = os.environ["CF_PROJECT_ID"]
game_versions = [int(v) for v in os.environ["CF_IDS"].split(",") if v]
game_names = [n for n in os.environ["CF_NAMES"].split(",") if n]
required = [s for s in os.environ.get("CF_REQUIRED", "").split(",") if s]
optional = [s for s in os.environ.get("CF_OPTIONAL", "").split(",") if s]

base = "https://minecraft.curseforge.com"

def multipart(fields, files):
    boundary = "----sspaste-cf"
    body = bytearray()
    for name, value in fields.items():
        body.extend(f"--{boundary}\r\n".encode())
        body.extend(f'Content-Disposition: form-data; name="{name}"\r\n\r\n'.encode())
        body.extend(value.encode())
        body.extend(b"\r\n")
    for name, filename, content_type, payload in files:
        body.extend(f"--{boundary}\r\n".encode())
        body.extend(f'Content-Disposition: form-data; name="{name}"; filename="{filename}"\r\n'.encode())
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
    "displayName": f"SS Paste {version} ({game_names[0]})",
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
}

upload_modrinth "$FABRIC_JAR" "fabric,quilt"
upload_modrinth "$NEOFORGE_JAR" "neoforge"
upload_curseforge "$FABRIC_JAR" "$FABRIC_CF_IDS" "$FABRIC_CF_NAMES"
upload_curseforge "$NEOFORGE_JAR" "$NEOFORGE_CF_IDS" "$NEOFORGE_CF_NAMES"

echo "==> updating the /dl/ mirror"
if [ -n "${DOWNLOADS_DIR:-}" ] && [ -d "$DOWNLOADS_DIR" ]; then
	for pair in "fabric:$FABRIC_JAR" "neoforge:$NEOFORGE_JAR"; do
		loader="${pair%%:*}"; src="${pair#*:}"
		name="sspaste-$VERSION-$loader.jar"
		cp "$src" "$DOWNLOADS_DIR/$name"
		( cd "$DOWNLOADS_DIR" && sha256sum "$name" > "$name.sha256" )
	done
	for old in "$DOWNLOADS_DIR"/sspaste-*.jar; do
		base="$(basename "$old")"
		case "$base" in
			"sspaste-$VERSION-fabric.jar"|"sspaste-$VERSION-neoforge.jar") ;;
			*) rm -f "$old" "$old.sha256" ;;
		esac
	done
	echo "  mirror now serves sspaste-$VERSION-{fabric,neoforge}.jar"
fi

echo
echo "Released SS Paste $VERSION for MC $MC"
echo "  GitHub:     https://github.com/Taikin12/sspaste/releases/tag/$TAG"
echo "  Modrinth:   https://modrinth.com/mod/sspaste/versions?q=$VERSION"
echo "  CurseForge: https://www.curseforge.com/minecraft/mc-mods/ss-paste/files"
