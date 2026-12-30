# Desktop app and releases

`desktop/` is an Electrobun shell that wraps the web build (`dist/`) in a webview.
It uses WebView2 on Windows and WebKitGTK on Linux.

## Run and build locally

Install Hutch, the Electrobun CLI, then build from the repository root:

```sh
curl -fsSL https://hutch.blackboard.sh/hutch/install.sh | sh
bun run desktop:dev      # build the web bundle and launch the app
bun run desktop:build    # installers for the current OS in desktop/artifacts/ (canary channel)
```

Both commands run `bun run build` first and copy `dist/` to `desktop/web/`, so build the engine (`bun run engine`) beforehand.

## Publish a release

1. Set `app.version` in `desktop/electrobun.config.ts`, for example `0.1.0-alpha.2`, and merge it to `main`.
2. Push a matching tag from `main`:

   ```sh
   git tag v0.1.0-alpha.2
   git push origin v0.1.0-alpha.2
   ```

`.github/workflows/release-desktop.yml` then:

1. Checks that the tag matches `app.version`.
2. Builds and tests the web bundle (the reusable `build-web.yml`).
3. Builds the Windows x64 and Linux x64 apps.
4. Publishes a GitHub prerelease with both installers.

The workflow can also run by hand (`workflow_dispatch`). A manual run builds the apps as workflow artifacts but publishes no release.
