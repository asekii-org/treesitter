..
   ---
   title: VSCodium / VS Code
   description: Install and set up the Tree-sitter extension in VSCodium or VS Code.
   tags: [vscode, vscodium, extension, lsp]
   ---

VSCodium / VS Code
==================

.. contents::
   :local:

Installing
----------

Install **Tree-sitter LSP** (``shpeckman.treesitter-lsp``) from Open VSX in
VSCodium. Release packages cover Linux x64 and arm64 only for now. In VS Code, download the Linux ``.vsix`` from `GitHub Releases
<https://github.com/asekii-org/treesitter/releases/latest>`_ and choose
**Install from VSIX**. Platform packages include ``treesitter-lsp``; the universal package downloads the matching
server from the extension's release, verifies its SHA-256 digest and caches it in
the extension's global storage. No compiler, Crystal or Node.js installation
is needed.

Run **Tree-sitter LSP: Install Grammar** and select one or more languages.
Required injection grammars install automatically. Grammar archives and their
queries are verified against the grammar index before atomically replacing an
earlier installation. **Tree-sitter LSP: Update Installed Grammars** updates
them. The server restarts after either command.

The command **Tree-sitter LSP: Restart Server** restarts the server after a
manual configuration change. Its log is in the **Tree-sitter LSP** output
channel. A missing grammar notification offers the installation command.

Settings
--------

.. list-table::
   :header-rows: 1
   :widths: 35 65

   * - Setting
     - Meaning
   * - ``treesitterLsp.path``
     - optional executable override; empty uses the bundled or verified downloaded server
   * - ``treesitterLsp.serverIndex``
     - optional HTTPS server release index for a mirror; empty uses the extension's matching release
   * - ``treesitterLsp.queryDirectories``
     - directories searched for query files before the installed ones
   * - ``treesitterLsp.diagnostics``
     - severity of syntax errors: ``error`` (default), ``warning``,
       ``information``, ``hint`` or ``off``
   * - ``treesitterLsp.languages``
     - language ids to handle; empty for every file

``treesitter-lsp --version`` prints the server version, supported grammar ABI
and grammar pack schema. The client accepts servers in the same release train;
an incompatible universal download is rejected before it is run.

Extension API
-------------

VS Code shows only the semantic tokens of the provider whose document selector
matches best, and a language-specific provider beats this client's
every-file selector. Such an extension can merge the server's tokens into its
own through the API the client exports:

.. code-block:: js

   const api = await vscode.extensions.getExtension("shpeckman.treesitter-lsp").activate();
   const tokens = await api.semanticTokens(document);
   // [[line, column, length, "keyword", ["defaultLibrary"]], ...], or undefined

Lines and columns are zero-based UTF-16 positions. ``semanticTokens`` returns
``undefined`` while no server runs or when ``treesitterLsp.languages`` excludes
the document. The Crystal doc comment extension (``shpeckman.crystal-doc``)
uses it.

Source package
--------------

Open VSX or release installation is preferred. To build a package from a checkout:

.. code-block:: sh

   shards build --release treesitter-lsp
   cd editors/vscode
   npm ci
   TREESITTER_LSP_BINARY=../../bin/treesitter-lsp npm run package -- --target linux-x64

Use the target appropriate for the editor: ``linux-x64``, ``linux-arm64``,
``darwin-x64``, ``darwin-arm64``, ``win32-x64`` or ``win32-arm64``. The binary
is staged in ``bin/`` and the extension is bundled with esbuild. ``npm test``
runs download, checksum and compatibility unit tests.

Integration checks
------------------

``editors/vscode/test/run.sh`` runs the extension's checks inside VSCodium
with a throwaway profile (needs ``bin/treesitter-lsp``). ``CODIUM`` names the
editor executable, ``TSLSP_QUERIES`` an extra query directory.
