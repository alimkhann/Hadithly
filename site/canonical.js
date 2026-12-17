(function () {
  "use strict";

  var PROVIDERS = ["sunnah_now", "sunnah_com", "local_dump"];
  var PREFIX = "/hadith/";
  var COLLECTION_SLUG_PATTERN = /^[a-z][a-z0-9-]{1,31}$/;
  var PROVIDER_HADITH_ID_PATTERN = /^[1-9][0-9]{0,11}(\.[0-9]{1,12})*$/;

  var status = document.getElementById("canonical-status");
  var resolvedEl = document.getElementById("canonical-resolved");
  var invalidEl = document.getElementById("canonical-invalid");
  var notFoundEl = document.getElementById("canonical-notfound");
  var appActionsEl = document.getElementById("canonical-app-actions");

  function show(element) {
    element.removeAttribute("hidden");
  }

  function parsePath(path) {
    var trimmed = path.endsWith("/") ? path.slice(0, -1) : path;
    if (trimmed.indexOf(PREFIX) !== 0) return null;
    var rest = trimmed.slice(PREFIX.length);
    var segments = rest.split("/");
    var provider = segments.length === 3 ? segments.shift() : null;
    if (provider !== null && !PROVIDERS.includes(provider)) return null;
    if (segments.length !== 2) return null;
    if (!COLLECTION_SLUG_PATTERN.test(segments[0])) return null;
    if (!(segments[0] === "muslim" && segments[1] === "0") &&
        !PROVIDER_HADITH_ID_PATTERN.test(segments[1])) return null;
    return { provider: provider, collectionSlug: segments[0], providerHadithId: segments[1] };
  }

  function setElementText(id, text) {
    document.getElementById(id).textContent = text;
  }

  function showInvalid() {
    status.setAttribute("hidden", "");
    show(invalidEl);
  }

  function showNotFound() {
    status.setAttribute("hidden", "");
    show(notFoundEl);
  }

  function showAppActions(href) {
    document.getElementById("canonical-open-app").setAttribute("href", href);
    show(appActionsEl);
  }

  function renderResolved(result) {
    setElementText("canonical-reference", result.referenceDisplay);
    var meta = result.collectionName;
    if (result.narrator) meta += " · Narrated by " + result.narrator;
    meta += " · Source: " + result.sourceName;
    setElementText("canonical-meta", meta);

    var scope = document.getElementById("canonical-scope");
    scope.textContent = result.authenticity.sourceLabel + " · " + result.sourceName;
    scope.setAttribute("title", result.authenticity.sourceUrl);

    var text = result.text;
    var textSection = document.getElementById("canonical-text");
    var unlicensed = document.getElementById("canonical-unlicensed");
    if (text.visible) {
      setElementText("canonical-arabic", text.arabicText);
      var translationBlock = document.getElementById("canonical-translation-block");
      var englishNote = document.getElementById("canonical-english-note");
      var fallbackNote = document.getElementById("canonical-fallback-note");
      var translationEl = document.getElementById("canonical-translation");
      if (text.translation) {
        translationEl.textContent = text.translation.content;
        translationEl.setAttribute("dir", text.translation.isRTL ? "rtl" : "ltr");
        translationEl.setAttribute("lang", text.translation.language);
        show(translationBlock);
        var notices = [];
        if (text.translationFallback) {
          notices.push("This translation is in the same language, but not the regional version requested.");
        }
        if (text.translation.sourceKind === "gemini_ai") {
          notices.push(
            "Translation: " + text.translation.sourceLabel + "-generated text. " +
            "Hadithly never presents AI text as authoritative."
          );
        }
        if (notices.length) {
          fallbackNote.textContent = notices.join(" ");
          show(fallbackNote);
        }
      } else if (text.providerEnglish) {
        translationEl.textContent = text.providerEnglish;
        translationEl.setAttribute("dir", "ltr");
        translationEl.setAttribute("lang", "en");
        show(translationBlock);
        if (text.translationRequested) {
          show(fallbackNote);
        } else {
          show(englishNote);
        }
      }
      show(textSection);
    } else {
      show(unlicensed);
    }

    status.setAttribute("hidden", "");
    show(resolvedEl);
  }

  function fetchResult(route, params) {
    var args = {
      collectionSlug: route.collectionSlug,
      providerHadithId: route.providerHadithId,
    };
    if (route.provider) args.provider = route.provider;
    var locale = params.get("locale");
    if (locale) args.locale = locale;
    var pos = params.get("pos");
    if (pos) args.pos = pos;
    return fetch(window.HADITHLY_CONVEX_URL + "/api/query", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        path: "hadiths:resolveCanonicalLink",
        args: args,
        format: "json",
      }),
    }).then(function (response) {
      if (!response.ok) throw new Error("resolver " + response.status);
      return response.json();
    });
  }

  function run() {
    var href = window.location.href;
    var route = parsePath(window.location.pathname);
    if (!route) {
      showInvalid();
      return;
    }

    var params = new URLSearchParams(window.location.search);
    var providers = params.getAll("provider");
    if (providers.length) {
      if (route.provider || providers.length !== 1 || !PROVIDERS.includes(providers[0])) {
        showInvalid();
        return;
      }
      route.provider = providers[0];
    }
    fetchResult(route, params).then(function (payload) {
      var result = payload && payload.value;
      if (!result) throw new Error("empty resolver result");
      var expected = route.provider && [route.provider, route.collectionSlug, route.providerHadithId].join(":");
      if (result.status === "not_found" || (expected && result.canonicalId !== expected)) {
        showNotFound();
      } else {
        renderResolved(result);
      }
      showAppActions(href);
    }).catch(function () {
      status.textContent = "This hadith could not load on the web.";
      showAppActions(href);
      if (window.HadithlyDiagnostics) window.HadithlyDiagnostics.failure();
    });
  }

  run();
})();
