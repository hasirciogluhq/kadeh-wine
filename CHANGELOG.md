# Changelog

## 1.0.0 (2026-12-21)


### Features

* **loader:** opt the Wine loader into macOS Game Mode ([8155b20](https://github.com/hasirciogluhq/kadeh-wine/commit/8155b20933f1e42530ae3070308f70d0b316e9d6))
* **ntdll:** search WINEDLLPATH_PREPEND before Wine's own dlls ([ffa1d9c](https://github.com/hasirciogluhq/kadeh-wine/commit/ffa1d9c6aed40da67a7460e7dac1071ebf995815))
* **ntdll:** WINE_APPEND_CMDLINE appends arguments to matching programs ([6dac782](https://github.com/hasirciogluhq/kadeh-wine/commit/6dac7821be60191e7633f124011139a49300e3fb))
* **ntdll:** WINEDLLPATH_PREPEND_EXCLUDE keeps Wine's dlls for listed programs ([7dc2421](https://github.com/hasirciogluhq/kadeh-wine/commit/7dc242143a14bdaf109f91e37e0f5d60f3eeaa9d))
* **winemac:** send sub-pixel relative mouse moves while a game holds the cursor ([6c4352f](https://github.com/hasirciogluhq/kadeh-wine/commit/6c4352f3af5b65b01a4aa70d67c057b7ea3859da))


### Bug Fixes

* **build:** drop the nm check of the Rust archive ([24b6a20](https://github.com/hasirciogluhq/kadeh-wine/commit/24b6a20ca8c80a99bf0ddf349b08ef52b7578911))
* **build:** link kadeh-winemac with -l and an -L path from configure ([24af2b3](https://github.com/hasirciogluhq/kadeh-wine/commit/24af2b35dfb1a67ff6b96a2a7dbd928c480ecf25))
* **build:** use Xcode clang for the unix side and drop --with-opengl ([d081d87](https://github.com/hasirciogluhq/kadeh-wine/commit/d081d874abeec419b9cb6e1960e748781f701038))
* **package:** ship versioned dylib names with [@loader](https://github.com/loader)_path references ([3674f85](https://github.com/hasirciogluhq/kadeh-wine/commit/3674f8504b46ac0601d641ab68080408864a8658))


### Documentation

* Steam loading user data analysis ([a36e47f](https://github.com/hasirciogluhq/kadeh-wine/commit/a36e47fc2ac337fe34899b842e510388e3b6ebec))


### Build

* add dev-sync.sh to sync incremental builds into a kadeh runtime ([df7b1b5](https://github.com/hasirciogluhq/kadeh-wine/commit/df7b1b5ff8ce9dc2869cecdefdd57785f1be5e0a))
* add Wine build pipeline, CI with ccache and release-please ([1f4ea06](https://github.com/hasirciogluhq/kadeh-wine/commit/1f4ea06f6e688a74c6356d6581fc9f2db3d73faf))
* build from the in-tree Wine source ([b5e74d4](https://github.com/hasirciogluhq/kadeh-wine/commit/b5e74d47ab4831759c0bedcc9523caafc6823d1c))
* compile PE with mingw-w64 GCC; clang's byte-wide BOOLEAN args hung GetLogicalDrives (Steam loading user data) ([8f0a225](https://github.com/hasirciogluhq/kadeh-wine/commit/8f0a22517cc5bb21fdab5ac9dece8e677bdc2afc))
* cross-build x86_64 Wine natively on Apple silicon ([099f2db](https://github.com/hasirciogluhq/kadeh-wine/commit/099f2dbabdb8ee68383c2b38a90c29e6265a6a1f))
* drop Homebrew, build cached dependencies with llvm-mingw ([b36f320](https://github.com/hasirciogluhq/kadeh-wine/commit/b36f3200c88bdb22b04d7a0fda4774ce8889ddef))
* link wineserver with libinotify-kqueue; fix silent dylib copy abort ([e7c0fbc](https://github.com/hasirciogluhq/kadeh-wine/commit/e7c0fbcbbdd8b218c806e2962d20982bc9176e2d))
* track the Wine source tree in git ([5851b26](https://github.com/hasirciogluhq/kadeh-wine/commit/5851b260805ec9f83fd6e9b8cb7dffd03c7db9c8))
