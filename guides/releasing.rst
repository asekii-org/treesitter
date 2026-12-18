Releasing
=========

``v*`` tags run ``.github/workflows/release.yml``. The workflow builds
standalone Linux x64 and arm64 servers and grammar packs (macOS and Windows
are disabled in the matrices for now; the tooling still supports them),
platform-specific VSIX files and a verified-download universal VSIX. It merges
``grammar-packs.json`` and ``servers.json``, generates ``SHA256SUMS`` and
attaches every archive and index to the GitHub release.

Each pack records a digest of its sources (registry entry with its pinned
revision, CLI version, ABI, platform, queries, licenses and a local grammar's
sources). The build matrix leaves out grammars whose digest equals the previous
release's, and the merged index keeps that release's asset for them, so only
changed packs are built and uploaded; this keeps a release under GitHub's
1000-asset limit. Bump ``PACK_FORMAT`` in ``tools/release.cr`` when the pack
layout changes, to rebuild every pack. Deleting an earlier release therefore breaks the packs later indexes
reuse from it. Assets are uploaded one at a time with backoff into a draft
release that is published once complete; rerunning the job skips assets
already uploaded.

One-time publication setup
--------------------------

* Publication targets Open VSX and GitHub Releases. Microsoft Marketplace
  publication is intentionally not configured; VS Code users install the
  released ``.vsix`` directly.
* Create the ``marketplace`` GitHub environment and restrict it to release
  tags if approval is desired.
* Create an Open VSX access token for the namespace owner and store it as
  the ``OVSX_PAT`` secret in that environment. The workflow creates the
  ``shpeckman`` namespace when it does not exist. Open VSX does not use GitHub
  OIDC.
* Run the workflow manually once without publication to validate the complete
  artifact set before the first tag publication.

Hybrid grammar packing
----------------------

linux-x64 grammar packs are built on a maintainer's x86-64 Linux machine, linux-arm64
packs in CI. Before pushing the tag:

.. code-block:: sh

   # bump shard.yml and editors/vscode, commit and push main first
   tools/release-local.sh -j 4
   git tag -a vX.Y.Z -m vX.Y.Z && git push origin vX.Y.Z

The script builds the linux-x64 grammars whose sources changed since the previous
release, creates the draft release and uploads their packs with the partial index
``grammar-packs-linux-x64-local.json``. When the pre-push hook starts it during
``/project:ship``, it waits for ``origin/main`` and also accepts the release that
``/project:ship`` has already published; repeated uploads are safe. The tag build
fails in ``assemble`` when that index is missing; it merges it with the CI packs,
deletes it from the release and publishes. Grammar libraries built on a current
distribution need only
``GLIBC_2.14``, so they run on older ones.

Version compatibility
---------------------

``shard.yml`` is the release version source. ``tools/release.cr`` derives the
server and pack compatibility interval from its minor version (for example,
``>=0.6.0 <0.7.0``). The VS Code manifest and lock file use the same version,
and ``treesitter-lsp --version`` reports the interval. Automatic server and
grammar downloads use the matching ``vX.Y.Z`` release index, not ``latest``,
so a newer incompatible release cannot break an older installation.
Independent package versions are possible only when their explicit
compatibility ranges are also updated; the release train avoids that ambiguity.

Grammar packs contain the pinned source revision, ABI, query-inheritance
dependencies, byte size and SHA-256 digest. Their archives are platform
specific. ``tools/grammars.sh`` remains the developer build route; users install
the resulting verified archives through ``treesitter-lsp grammar`` or the VS
Code command.

Validation
----------

Pull requests run the Crystal suite, client unit tests, production dependency
audit, universal VSIX build and release-tool compilation. A tag build tests
each server with ``--version``. Before publication, inspect the GitHub release
for all platform VSIX files, standalone archives, raw server binaries,
grammar archives, both JSON indexes and checksums. Install one platform VSIX
and one standalone archive in clean profiles, install a grammar and restart
its client.
