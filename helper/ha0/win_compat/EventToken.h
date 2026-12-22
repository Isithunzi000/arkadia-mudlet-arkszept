// Shim tylko dla MinGW cross-kompilacji na linuksowym systemie plikow:
// mingw-w64 instaluje naglowek jako eventtoken.h (male litery), a WebView2.h
// wlacza EventToken.h (jak na Windows, gdzie wielkosc liter nie rozroznia plikow).
#pragma once
#include <eventtoken.h>
