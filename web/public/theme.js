(() => {
  const preference = window.matchMedia("(prefers-color-scheme: dark)");
  const key = "katari-theme";
  const page = document.documentElement;

  function readPreference() {
    try {
      return localStorage.getItem(key);
    } catch {
      return null;
    }
  }

  const saved = readPreference();
  page.dataset.theme = saved === "light" || saved === "dark" ? saved : preference.matches ? "dark" : "light";

  document.addEventListener("DOMContentLoaded", () => {
    const button = document.querySelector(".theme");
    const update = (dark) => {
      page.dataset.theme = dark ? "dark" : "light";
      button.setAttribute("aria-pressed", String(dark));
      button.title = dark ? "Switch to light mode" : "Switch to dark mode";
    };
    const followSystem = () => update(preference.matches);
    update(page.dataset.theme === "dark");
    button.hidden = false;
    if (!saved) preference.addEventListener("change", followSystem);

    button.addEventListener("click", () => {
      preference.removeEventListener("change", followSystem);
      update(page.dataset.theme !== "dark");
      try {
        localStorage.setItem(key, page.dataset.theme);
      } catch {
        // The switch still works when the browser blocks storage.
      }
    });
  });
})();
