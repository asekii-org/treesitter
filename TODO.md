# TODO

## Grammar pack building: CI vs local

Decision: GitHub Actions builds and publishes all release packs. Local packing is a stopgap only.

### Why CI

- Reproducible: clean runners, pinned compiler and grammar revisions. Local `~/.local/lib` holds whatever `tools/grammars.sh` built (other compiler, flags).
- linux-arm64 built natively on `ubuntu-24.04-arm`; local x64 cannot.
- Release index carries real URLs and SHA-256 values; a local index points at `file://`.
- Free runners for a public repository.

### CI costs

- ~900 packs per full release hit GitHub's secondary rate limit (v0.7.3) and API rate limit (v0.7.4).
- 32 grammar jobs per release take long.

### When local packing is fine

- Own machines while a release is pending (mainframe, 2026-12-15: `tools/release.cr grammar-packs` + `merge-packs`, index rewritten to `file:///tmp/packs/`, `grammar install --all --index file://...`).
- Testing a grammar before tagging.
- Never as published release assets: users would get binaries CI did not build.

## Done (v0.7.4): build only changed grammars in CI

- Each pack records a source digest (registry entry, CLI version, ABI, platform, queries, licenses, local grammar sources, `PACK_FORMAT`), computable without building.
- `grammar-matrix --previous` leaves out grammars whose digest equals the previous release's; `merge-packs --previous` keeps that release's assets for them.
- v0.7.4 still builds everything (earlier indexes carry no digests); from 0.7.5 on, a release builds and uploads changed packs only.

## Done: hybrid packing

- linux-x64 packs: `tools/release-local.sh` here, started by the pre-push hook when a `grammars-*` tag is pushed. linux-arm64: CI. Local libraries need only GLIBC_2.14.
- Workflow waits up to 60 minutes for `grammar-packs-linux-x64-local.json` on the release, then fails assemble.

## Open

- Push the first `grammars-*` tag before the next `v*` tag: it creates `grammar-index-1`, which servers built from now on read and `release.yml` checks.
- Verify the first incremental release (0.7.5) builds only changed grammars and the merged index stays complete (454 grammars x 2 platforms).
