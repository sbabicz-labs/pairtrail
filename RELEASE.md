# Publish Pairtrail

Follow [GitHub’s immutable release guidance](https://docs.github.com/en/code-security/concepts/supply-chain-security/immutable-releases). A maintainer stages every file on a draft, checks the upload and publishes once. Ship corrections to the app, SBOM, video or checksums under a new version. Never move a tag, delete a release to replace it or weaken the tag rules.

## Build the tested commit

Update `Release.current` in [Release.swift](Sources/Pairtrail/Release.swift), both version fields in [Info.plist](Resources/Info.plist) and any affected tests, walkthrough and skill instructions. Use a new stable `X.Y.Z` greater than the current release. Push the source commit to `main` and wait for [Namespace CI](.github/workflows/ci.yml). CI checks Linux. Build the universal app on macOS in a fresh checkout of that exact commit.

Run these blocks in order in one Bash shell with Xcode, Python 3, GitHub CLI and jq. Stop on errors. Confirm the [tag rules](https://github.com/sbabicz-labs/pairtrail/rules/30355162) cover all tags with no exclusions or bypasses. The [gh-lockdown audit](https://github.com/sbabicz-labs/gh-lockdown/blob/c56e40b1ab73d14665b6e84158bcfa78385e1d47/README.md) uses `--actions=local` for this repository.

```sh
set -euo pipefail
repo=sbabicz-labs/pairtrail
commit=$(git rev-parse --verify HEAD)
changes=$(git status --porcelain)
test -z "$changes"
test "$(gh api "repos/$repo" --jq .id)" = 1509119283
test "$(gh api "repos/$repo/immutable-releases" --jq .enabled)" = true
test "$(gh run list -R "$repo" -w ci.yml -b main -c "$commit" -L 1 --json conclusion --jq '.[0].conclusion')" = success

make test
swift test -c release --enable-code-coverage
swift test --sanitize address
swift test --sanitize thread
make sbom
bash Tests/cli.sh dist/pairtrail
version=$(dist/pairtrail --version)
tag="v$version"
archive="Pairtrail-$version-macOS-universal.zip"
bom="Pairtrail-$version.cdx.json"
stage=$(mktemp -d)
cp "dist/$archive" "dist/$bom" dist/SHA256SUMS dist/how-to.mp4 "$stage/"
(cd "$stage" && shasum -a 256 -c SHA256SUMS)
```

Review the [security checks](docs/security-and-stability.md). Match the SBOM’s source commit, archive SHA-256 and version to the build. Prepare release notes outside the checkout with the full commit, checksum-pinned installer, upgrade command and signing limits. Set `notes` to that file’s path.

## Review the draft

Check for an existing draft before creating one. If an upload is interrupted, inspect the draft and resume only after confirming its target. A published tag is never reusable.

```sh
test -s "${notes:?Set notes to the release notes file}"
existing=$(git ls-remote --refs "https://github.com/$repo.git" "refs/tags/$tag")
test -z "$existing"
gh api --paginate "repos/$repo/releases" | jq -es --arg t "$tag" 'all(.[][]; .tag_name != $t)'
gh release create "$tag" -R "$repo" --target "$commit" --draft \
  --title "Pairtrail $version" --notes-file "$notes" \
  "$stage/$archive" "$stage/$bom" "$stage/SHA256SUMS" "$stage/how-to.mp4"
gh release view "$tag" -R "$repo" --json tagName,targetCommitish,isDraft,isPrerelease,body,assets
draft=$(mktemp -d)
gh release download "$tag" -R "$repo" --dir "$draft"
diff -rq "$stage" "$draft"
```

Confirm the exact tag and commit, draft status, stable release setting, notes and exactly four matching files. Check the installer’s hash against the staged ZIP. After publication the title, notes and latest designation can still change. Pin the tag, commit and file hashes.

## Publish once and verify

```sh
test "$(gh api "repos/$repo/immutable-releases" --jq .enabled)" = true
gh release view "$tag" -R "$repo" --json tagName,targetCommitish,isDraft,isPrerelease,assets |
  jq -e --arg t "$tag" --arg sha "$commit" '
    .isDraft == true and .isPrerelease == false and .tagName == $t and .targetCommitish == $sha
    and (.assets | length == 4 and all(.[]; .state == "uploaded"))'
gh release edit "$tag" -R "$repo" --draft=false --latest
gh api "repos/$repo/releases/tags/$tag" | jq -e --arg sha "$commit" \
  '.immutable == true and .draft == false and .prerelease == false and .target_commitish == $sha'
gh api "repos/$repo/git/ref/tags/$tag" | jq -e --arg sha "$commit" \
  '.object.type == "commit" and .object.sha == $sha'
gh release verify "$tag" -R "$repo"
published=$(mktemp -d)
gh release download "$tag" -R "$repo" --dir "$published"
diff -rq "$stage" "$published"
for file in "$published"/*; do
  gh release verify-asset "$tag" "$file" -R "$repo"
done
(cd "$published" && shasum -a 256 -c SHA256SUMS)
bash Tests/update-check.sh
```

If GitHub’s [signed release record](https://docs.github.com/en/code-security/how-tos/secure-your-supply-chain/secure-your-dependencies/verify-release-integrity) is pending, retry verification without publishing again. Stop on any mismatch.

In a separate documentation commit, pin the [installer](README.md#install-on-macos), [version table](README.md#versions), source build, media and SBOM links to the verified release. Test the installer in an empty temporary home and the upgrade on a disposable copy of the previous version. Compare both bundles with the verified download. Record the results in the security review.
