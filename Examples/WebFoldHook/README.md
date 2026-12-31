# Ouro HX for web's fold hook on an iPhone Duo

A page that puts its rail where `useFoldPosture`, `useViewportSize` and `resolveFoldNavPlacement` say, opened in the gallery's web view with `-webFold hook`. `FoldPostureTests` folds and turns an iPhone Duo simulator around it, in CI's `gallery-duo` job on `main`.

`ouro-ui/` holds the hook's files from the Ouro HX for web release that `upstream-sources.lock.json` names. [Ouro Current](https://github.com/ourostack/ouro-ui/blob/main/scripts/current/README.md) moves them to each new release, so never edit them here: change the hook in [ourostack/ouro-ui](https://github.com/ourostack/ouro-ui).

```sh
(cd Examples/WebFoldHook && npm ci && npm run build)   # writes the gallery's web-fold-hook.html, which git ignores
(cd Examples/OuroHXGallery && xcodegen generate)
```
