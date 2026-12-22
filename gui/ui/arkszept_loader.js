// arkadia_arkszept — loader modulow ESM (fala W0)
// Skrypt tresci w swiecie IZOLOWANYM (brak "world" w manifeście). Dlaczego
// nie w MAIN jak shim? W MV3 MAIN world nie widzi chrome.runtime, a
// document.currentScript jest zawsze null dla skryptow tresci — stary
// loader w shimie (extensionBaseUrl) zwradal null i plugin w ogole nie
// wstawal w produkcji (repro: /arkszept lecialo do gry jako zwykla
// komenda). Swiat izolowany ma pelne API rozszerzenia; DOM jest wspolny,
// wiec wstrzykniety <script type="module"> wykonuje sie w MAIN i widzi
// window.__arkszept_shim ustawiane przez shima. Jedyna sciezka ladowania
// modulow — zero fallbackow. Tryb inject (testy firefox/webkit) nie ma
// rozszerzenia: tam modul dokleja INJECT_INIT adaptera e2e.
(function () {
  'use strict';

  if (window.__arkadia_arkszept_loader__) return;
  window.__arkadia_arkszept_loader__ = true;

  var url = null;
  try {
    if (typeof chrome !== 'undefined' && chrome.runtime && chrome.runtime.getURL) {
      url = chrome.runtime.getURL('arkszept_main.js');
    }
  } catch (e) { /* loader nigdy nie wolno przerwac klienta */ }

  if (!url || !document.documentElement) return;

  var s = document.createElement('script');
  s.type = 'module';
  s.src = url;
  document.documentElement.appendChild(s);
})();
