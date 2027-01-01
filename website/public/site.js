const switcher = document.querySelector(".switcher");
const viewer = document.querySelector(".window");
const buttons = switcher.querySelectorAll("button");
const images = viewer.querySelectorAll("img");
const captions = document.querySelectorAll("[data-for]");

for (const button of buttons) {
  button.addEventListener("click", () => {
    const id = button.getAttribute("aria-controls");
    const selected = document.getElementById(id);
    for (const option of buttons) option.setAttribute("aria-pressed", String(option === button));
    for (const image of images) {
      const backdrop = image.id === "library" && selected.classList.contains("sheet");
      image.hidden = image !== selected && !backdrop;
      image.setAttribute("aria-hidden", String(image !== selected));
    }
    for (const caption of captions) caption.hidden = caption.dataset.for !== id;
    viewer.href = selected.src;
    viewer.setAttribute("aria-label", "Enlarge screenshot. " + selected.alt);
  });
}
switcher.hidden = false;

// Use the same redirect as the buttons. HEAD follows it without fetching the disk image.
try {
  const download = document.querySelector("a.button");
  const response = await fetch(download.href, { method: "HEAD", cache: "no-store" });
  const url = new URL(response.url);
  const version = /^\/updates\/TartyTime-(\d+\.\d+\.\d+-beta\.[1-9]\d*)\.dmg$/.exec(url.pathname)?.[1];
  const bytes = Number(response.headers.get("Content-Length"));
  if (response.ok && url.origin === location.origin && version &&
      response.headers.get("Content-Type") === "application/x-apple-diskimage" &&
      Number.isSafeInteger(bytes) && bytes > 0) {
    document.querySelector("[data-size]").textContent = " · " + (bytes / 1_000_000).toFixed(1) + " MB";
    document.querySelector("[data-version]").textContent = "v" + version;
  }
} catch {
  // The download and setup guide work without this optional metadata.
}
