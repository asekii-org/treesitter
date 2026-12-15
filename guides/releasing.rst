Releasing
=========

``v*`` tags run ``.github/workflows/release.yml``. The workflow builds
standalone Linux, macOS and Windows servers, all registry grammar packs,
platform-specific VSIX files and a verified-download universal VSIX. It merges
``grammar-packs.json`` and ``servers.json``, generates ``SHA256SUMS`` and
attaches every archive and index to the GitHub release.

One-time publication setup
--------------------------

* Create the ``shpeckman`` publisher and ``treesitter-lsp`` extension on both
  marketplaces if they do not exist.
* In the Visual Studio Marketplace publisher's **Trusted Publishing** page,
  create a policy with repository owner ``asekii-org``, repository
  ``treesitter``, workflow ``release.yml`` and environment ``marketplace``.
  The ``publish`` job has ``id-token: write`` and calls ``vsce publish
  --oidc``; no Azure PAT is stored. For a private repository, run the workflow
  within 48 hours to activate the new policy permanently.
* Create the ``marketplace`` GitHub environment and restrict it to release
  tags if approval is desired.
* Create an Open VSX access token for the namespace owner, create the
  ``shpeckman`` namespace with ``ovsx create-namespace shpeckman`` and store
  the token as the ``OVSX_PAT`` secret in that environment. Open VSX does not
  use GitHub OIDC.
* Run the workflow manually once without publication to validate the complete
  artifact set before the first tag publication.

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
