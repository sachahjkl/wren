// The HTML contains all the files. A system hint only adds a shortcut.
(() => {
  const hints = navigator.userAgentData;
  const platform = hints?.platform || navigator.platform || "";
  const touchMac = /^mac/i.test(platform) && navigator.maxTouchPoints > 1;
  const mobile = hints?.mobile || /android|iphone|ipad|ipod|mobile|cros/i.test(navigator.userAgent);
  const system = mobile || touchMac ? "" :
    /^mac/i.test(platform) ? "macos" :
    /^win/i.test(platform) ? "windows" :
    /^linux/i.test(platform) ? "linux" : "";

  for (const split of document.querySelectorAll(".split")) {
    const details = split.querySelector(":scope > details");
    const summary = details?.querySelector("summary");
    if (!summary) continue;
    const choices = [...details.querySelectorAll("nav a[data-os]")];
    const current = choices.find(link => link.dataset.os === system);
    if (system && current) {
      const primary = current.cloneNode(true);
      primary.querySelector("span").prepend(split.dataset.prefix ?? "Download for ");
      split.prepend(primary);
      current.setAttribute("aria-current", "true");
      summary.setAttribute("aria-label", split.dataset.choose || "Choose your platform");
      summary.querySelector("span").remove();
    }

    // Keep native disclosure and Tab behavior. Arrow keys move among the links.
    details.addEventListener("keydown", event => {
      if (event.altKey || event.ctrlKey || event.metaKey || event.shiftKey || !choices.length) return;
      const index = choices.indexOf(event.target);
      const last = choices.length - 1;
      let next;
      switch (event.key) {
        case "ArrowDown": next = index === last ? 0 : index + 1; break;
        case "ArrowUp": next = index <= 0 ? last : index - 1; break;
        case "Home": if (!details.open) return; next = 0; break;
        case "End": if (!details.open) return; next = last; break;
        default: return;
      }
      event.preventDefault();
      details.open = true;
      choices[next].focus();
    });
    document.addEventListener("keydown", event => {
      if (event.key !== "Escape" || !details.open) return;
      details.open = false;
      summary.focus();
    });
    document.addEventListener("click", event => {
      if (!details.contains(event.target) || event.target.closest("nav a")) details.open = false;
    });
    document.addEventListener("focusin", event => {
      if (!split.contains(event.target)) details.open = false;
    });
  }
})();
