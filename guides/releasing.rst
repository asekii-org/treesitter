..
   ---
   title: Releasing
   description: Release servers and grammar packs separately.
   tags: [releasing, grammars]
   ---

Releasing
=========

Servers and grammar packs are released separately, so a new grammar revision
needs no new server:

.. list-table::
   :header-rows: 1

   * - Tag
     - Workflow
     - Publishes
   * - ``vX.Y.Z``
     - ``release.yml``
     - servers, VSIX files, ``servers.json``, install scripts
   * - ``grammars-YYYY.MM.DD`` (``.N`` for another on the same day)
     - ``grammars.yml``
     - changed grammar packs, ``grammar-packs.json``

``release.yml`` builds standalone Linux x64 and arm64 servers (macOS and Windows
are disabled in the matrices for now; the tooling still supports them),
platform-specific VSIX files and a verified-download universal VSIX. It fails
when the live grammar index is missing or does not accept the new server.

``grammars.yml`` publishes the packs and their index in the dated release, then
copies the index to the release ``grammar-index-1``, where every installed
server reads it. The number is the index schema (``SCHEMA`` in
``src/tree_sitter/grammar_packs.cr``): raising it starts a new index release and
leaves older servers theirs. Only ``v*`` releases are marked latest, since the
install scripts download from the latest release.

Each pack records a digest of its sources (registry entry with its pinned
revision, CLI version, ABI, platform, queries, licenses and a local grammar's
sources). The build matrix leaves out grammars whose digest equals the live
index's, and the merged index keeps the earlier release's asset for them, so only
changed packs are built and uploaded; this keeps a release under GitHub's
1000-asset limit and its API rate limits, which a full set of about 900 packs
exceeds. Bump ``PACK_FORMAT`` in ``tools/release.cr`` when the pack
layout changes, to rebuild every pack. Never delete an earlier release that holds
packs: later indexes reuse them. Assets are uploaded one at a time with backoff
into a draft release that is published once complete; rerunning the job skips
assets already uploaded.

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

Releasing grammars
------------------

linux-x64 grammar packs are built on a maintainer's x86-64 Linux machine, linux-arm64
packs in CI. With the registry change on ``main`` and pushed, tag it:

.. code-block:: sh

   git tag -a grammars-2026.12.27 -m grammars-2026.12.27
   git push origin grammars-2026.12.27

The push hook then starts ``tools/release-local.sh`` in the background and logs to
``.git/packager-push.log``. Without the hook, run
``tools/release-local.sh -j 4 grammars-2026.12.27`` before pushing the tag. The script builds the linux-x64 grammars whose sources changed since the live
index, creates the draft release and uploads their packs with the partial index
``grammar-packs-linux-x64-local.json``; repeated uploads are safe. The workflow waits
up to 60 minutes for that index, fails without it, and merges it with the CI packs.
Grammar libraries built on a current distribution need only ``GLIBC_2.14``, so they
run on older ones.

A manual run of ``grammars.yml`` builds the CI packs without publishing.

Version compatibility
---------------------

``shard.yml`` is the version source of the server and the VS Code extension.
Automatic server downloads use the matching ``vX.Y.Z`` release.

``servers`` in ``tools/grammars.yml`` is the range of server versions that can
install the packs (``maximum`` is excluded). It is written into the index, and a
server outside it refuses the index. Raise ``maximum`` and release grammars before
a server version that reaches it; raise ``minimum`` only when packs need a newer
server.

Servers see new packs without an upgrade. To pin them, set
``TREESITTER_LSP_GRAMMAR_INDEX`` or pass ``--index`` with a dated release's index:

.. code-block:: sh

   treesitter-lsp grammar install lua --index \
     https://github.com/asekii-org/treesitter/releases/download/grammars-2026.12.27/grammar-packs.json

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
``servers.json`` and checksums, and a grammar release for its archives and
``grammar-packs.json``. Install one platform VSIX
and one standalone archive in clean profiles, install a grammar and restart
its client.
