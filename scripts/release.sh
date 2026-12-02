#!/usr/bin/env bash
# Release SS Paste for ONE Minecraft version branch.
#
# Usage:
#   scripts/release.sh <version> "<changelog>"                 # build + tag + publish
#   scripts/release.sh --from-release <tag> "<changelog>"      # publish an existing tag
#
# Run from the `26.3` or `1.21.1` branch (the branch name is the MC version).
# It publishes that branch's Fabric + NeoForge jars under one version number:
#   - GitHub release tag: v<version>-mc<mc>
#   - Modrinth: one version per loader (fabric/quilt, neoforge), same
#     version_number, so they group on the project page
#   - CurseForge: one file per loader
#   - /dl/ mirror: sspaste-<version>-mc<mc>-{fabric,neoforge}.jar
#
# Release both branches (26.3 and 1.21.1) with the same <version> to publish
# one "version" covering every supported MC version and loader.
#
# --from-release reuses an already built GitHub release (no bump/tag/CI), handy
# when uploads failed after the tag was pushed.
#
# Set SSPASTE_DRY_RUN=1 to print the plan without pushing or uploading.
#
# Configuration lives in ~/.config/sspaste/release.env
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="${SSPASTE_RELEASE_ENV:-$HOME/.config/sspaste/release.env}"
die() { echo "error: $*" >&2; exit 1; }

usage() { die 'usage: scripts/release.sh [--from-release <tag>] <version> "<changelog>"'; }

MODE="full"
FROM_TAG=""
if [ "${1:-}" = "--from-release" ]; then
	[ $# -eq 3 ] || usage
	MODE="from-release"
	FROM_TAG="$2"
	CHANGELOG="$3"
	case "$FROM_TAG" in v*-mc*) ;; *) die "tag must look like v<version>-mc<mc>: $FROM_TAG" ;; esac
	VERSION="${FROM_TAG#v}"; VERSION="${VERSION%-mc*}"; MC="${FROM_TAG##*-mc}"
	TAG="$FROM_TAG"
else
	[ $# -eq 2 ] || usage
	VERSION="$1"
	CHANGELOG="$2"
	[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$ ]] || die "not a version: $VERSION"
	BRANCH="$(git rev-parse --abbrev-ref HEAD)"
	case "$BRANCH" in
		26.3)   MC="26.3" ;;
		1.21.1) MC="1.21.1" ;;
		*) die "run from an MC-version branch (26.3 or 1.21.1); currently $BRANCH" ;;
	esac
	TAG="v$VERSION-mc$MC"
fi

case "$MC" in
	26.3)   CF_MC_ID=17045; CF_MC_NAME="26.3" ;;
	1.21.1) CF_MC_ID=11779; CF_MC_NAME="1.21.1" ;;
	*) die "unsupported Minecraft version: $MC" ;;
esac
CF_CLIENT_ID=9638
CF_FABRIC_ID=7499
CF_QUILT_ID=9153
CF_NEOFORGE_ID=10150

FABRIC_CF_IDS="$CF_MC_ID,$CF_CLIENT_ID,$CF_FABRIC_ID,$CF_QUILT_ID"
FABRIC_CF_NAMES="$CF_MC_NAME,Client,Fabric,Quilt"
NEOFORGE_CF_IDS="$CF_MC_ID,$CF_CLIENT_ID,$CF_NEOFORGE_ID"
NEOFORGE_CF_NAMES="$CF_MC_NAME,Client,NeoForge"

[ -f "$ENV_FILE" ] || die "missing $ENV_FILE"
# shellcheck source=/dev/null
source "$ENV_FILE"
export MODRINTH_TOKEN_FILE MODRINTH_PROJECT MR_REQUIRED MR_OPTIONAL
export CF_TOKEN CF_PROJECT_ID CF_REQUIRED CF_OPTIONAL
cd "$ROOT"

if [ "${SSPASTE_DRY_RUN:-0}" = "1" ]; then
	echo "DRY RUN ($MODE)"
	echo "  version : $VERSION"
	echo "  mc      : $MC"
	echo "  tag     : $TAG"
	echo "  fabric  -> Modrinth loaders=[fabric,quilt] game_versions=[$MC]"
	echo "             CurseForge ids=[$FABRIC_CF_IDS] names=[$FABRIC_CF_NAMES]"
	echo "  neoforge-> Modrinth loaders=[neoforge]      game_versions=[$MC]"
	echo "             CurseForge ids=[$NEOFORGE_CF_IDS] names=[$NEOFORGE_CF_NAMES]"
	echo "  /dl     -> sspaste-$VERSION-mc$MC-{fabric,neoforge}.jar"
	exit 0
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

cat > "$WORK/modrinth.mjs" <<'JS'
import fs from 'node:fs';
const [jar, version, changelog, project, required, optional, mc, loaders] = process.argv.slice(2);
const deps = [
  ...required.split(',').filter(Boolean).map(p => ({ project_id: p, dependency_type: 'required' })),
  ...optional.split(',').filter(Boolean).map(p => ({ project_id: p, dependency_type: 'optional' })),
];
const data = {
  name: `SS Paste ${version} (${mc})`,
  version_number: version,
  changelog,
  game_versions: [mc],
  version_type: 'release',
  loaders: loaders.split(',').filter(Boolean),
  featured: false,
  environment: 'client_only',
  dependencies: deps,
  file_parts: ['file'],
  primary_file: 'file',
  project_id: project,
};
const token = fs.readFileSync(process.env.MODRINTH_TOKEN_FILE, 'utf8').trim();
const fd = new FormData();
fd.append('data', JSON.stringify(data));
fd.append('file', new Blob([fs.readFileSync(jar)], { type: 'application/java-archive' }), jar.split('/').pop());
const res = await fetch('https://api.modrinth.com/v2/version', {
  method: 'POST',
  headers: { Authorization: token, 'User-Agent': 'sspaste-release-script/3.0' },
  body: fd,
});
const text = await res.text();
if (!res.ok) { console.error('Modrinth upload failed:', res.status, text); process.exit(1); }
const created = JSON.parse(text);
console.log('  version', created.id, created.version_number, JSON.stringify(created.loaders));
JS

cat > "$WORK/cf.mjs" <<'JS'
import fs from 'node:fs';
const [jar, version, changelog] = process.argv.slice(2);
const token = process.env.CF_TOKEN;
const project = process.env.CF_PROJECT_ID;
const ids = process.env.CF_IDS.split(',').filter(Boolean).map(Number);
const names = process.env.CF_NAMES.split(',').filter(Boolean);
const required = (process.env.CF_REQUIRED || '').split(',').filter(Boolean);
const optional = (process.env.CF_OPTIONAL || '').split(',').filter(Boolean);
const base = 'https://minecraft.curseforge.com';

async function post(path, fields, file) {
  const fd = new FormData();
  for (const [k, v] of Object.entries(fields)) fd.append(k, v);
  if (file) fd.append('file', new Blob([fs.readFileSync(file.path)], { type: 'application/java-archive' }), file.name);
  const res = await fetch(base + path, {
    method: 'POST',
    headers: { 'X-Api-Token': token, Accept: 'application/json' },
    body: fd,
  });
  const text = await res.text();
  if (!res.ok) { console.error('CurseForge request failed:', res.status, text); process.exit(1); }
  return JSON.parse(text);
}

const metadata = {
  changelog,
  changelogType: 'markdown',
  displayName: `SS Paste ${version} (${names[0]})`,
  releaseType: 'release',
  gameVersions: ids,
  gameVersionNames: names,
};
const uploaded = await post(`/api/projects/${project}/upload-file`, { metadata: JSON.stringify(metadata) }, { path: jar, name: jar.split('/').pop() });
console.log('  file', uploaded.id);

const relations = [
  ...required.map(s => ({ slug: s, type: 'requiredDependency' })),
  ...optional.map(s => ({ slug: s, type: 'optionalDependency' })),
];
if (relations.length) {
  await post(`/api/projects/${project}/update-file`, { metadata: JSON.stringify({ fileID: uploaded.id, relations: { projects: relations } }) }, null);
  console.log('  dependencies set');
}
JS

if [ "$MODE" = "full" ]; then
	[ -z "$(git status --porcelain)" ] || die "working tree is dirty; commit or stash first"
	git rev-parse -q --verify "refs/tags/$TAG" >/dev/null && die "tag $TAG already exists"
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
		echo "workflow $STATUS; retrying once" >&2
		gh run rerun "$RUN_ID" -R Taikin12/sspaste --failed >/dev/null || true
		for _ in $(seq 1 80); do
			STATUS="$(gh run view "$RUN_ID" -R Taikin12/sspaste --json status,conclusion --jq '.status+"/"+(.conclusion//"-")')"
			[ "${STATUS%%/*}" = completed ] && break
			sleep 15
		done
		[ "$STATUS" = completed/success ] || die "release workflow failed ($STATUS)"
		;;
	esac
else
	export PATH="$HOME/.local/bin:$PATH"
fi

echo "==> downloading release assets for $TAG"
gh release download "$TAG" -R Taikin12/sspaste -D "$WORK"
FABRIC_JAR="$(find "$WORK" -maxdepth 1 -name '*fabric*.jar' | head -1)"
NEOFORGE_JAR="$(find "$WORK" -maxdepth 1 -name '*neoforge*.jar' | head -1)"
[ -n "$FABRIC_JAR" ] || die "no fabric jar in release $TAG"
[ -n "$NEOFORGE_JAR" ] || die "no neoforge jar in release $TAG"

echo "==> Modrinth (fabric)"
node "$WORK/modrinth.mjs" "$FABRIC_JAR" "$VERSION" "$CHANGELOG" "$MODRINTH_PROJECT" "$MR_REQUIRED" "$MR_OPTIONAL" "$MC" "fabric,quilt"
echo "==> Modrinth (neoforge)"
node "$WORK/modrinth.mjs" "$NEOFORGE_JAR" "$VERSION" "$CHANGELOG" "$MODRINTH_PROJECT" "$MR_REQUIRED" "$MR_OPTIONAL" "$MC" "neoforge"

echo "==> CurseForge (fabric)"
CF_IDS="$FABRIC_CF_IDS" CF_NAMES="$FABRIC_CF_NAMES" node "$WORK/cf.mjs" "$FABRIC_JAR" "$VERSION" "$CHANGELOG"
echo "==> CurseForge (neoforge)"
CF_IDS="$NEOFORGE_CF_IDS" CF_NAMES="$NEOFORGE_CF_NAMES" node "$WORK/cf.mjs" "$NEOFORGE_JAR" "$VERSION" "$CHANGELOG"

echo "==> updating the /dl/ mirror"
if [ -n "${DOWNLOADS_DIR:-}" ] && [ -d "$DOWNLOADS_DIR" ]; then
	for pair in "fabric:$FABRIC_JAR" "neoforge:$NEOFORGE_JAR"; do
		loader="${pair%%:*}"; src="${pair#*:}"
		name="sspaste-$VERSION-mc$MC-$loader.jar"
		cp "$src" "$DOWNLOADS_DIR/$name"
		( cd "$DOWNLOADS_DIR" && sha256sum "$name" > "$name.sha256" )
	done
	for old in "$DOWNLOADS_DIR"/sspaste-*.jar; do
		base="$(basename "$old")"
		case "$base" in
			"sspaste-$VERSION-mc$MC-fabric.jar"|"sspaste-$VERSION-mc$MC-neoforge.jar") ;;
			"sspaste-"*"-mc$MC-"*) rm -f "$old" "$old.sha256" ;;
		esac
	done
	echo "  mirror now serves sspaste-$VERSION-mc$MC-{fabric,neoforge}.jar"
fi

echo
echo "Released SS Paste $VERSION for MC $MC"
echo "  GitHub:     https://github.com/Taikin12/sspaste/releases/tag/$TAG"
echo "  Modrinth:   https://modrinth.com/mod/sspaste/versions?q=$VERSION"
echo "  CurseForge: https://www.curseforge.com/minecraft/mc-mods/ss-paste/files"
