# KF6 core smoke test

Build against the host Qt/KF6 prefixes:

```sh
cmake -S . -B build -G Ninja \
  -DCMAKE_PREFIX_PATH="/tmp/qt-install;/tmp/kf6-install"
cmake --build build
```

Run through the XinM QPA plugin:

```sh
QT_QPA_PLATFORM=xinm \
QT_QPA_PLATFORM_PLUGIN_PATH=$PWD/../../platform/xinm/build \
LD_LIBRARY_PATH=/tmp/qt-install/lib:/tmp/kf6-install/lib/x86_64-linux-gnu \
./build/kf6_smoke
```
