/* Hostname identity affects appearance only; never auth or API routing. */
(() => {
  // Filled by deployment-hosts.js, which loads first.
  const versions = window.fogdropDeployments || {};
  const host = window.location.hostname;
  if (!Object.prototype.hasOwnProperty.call(versions, host)) return;
  const [name, title, splash] = versions[host];
  document.title = title;
  // Read by the startup cover in index.html (the body is not parsed yet here).
  if (splash) document.documentElement.dataset.fogdropSplash = splash;
  const update = (id, key, value) =>
    document.getElementById(id)?.setAttribute(key, value);
  update('fogdrop-touch-title', 'content', title);
  update('fogdrop-touch-icon', 'href', `branding/${name}-192.png`);
  update('fogdrop-favicon', 'type', 'image/svg+xml');
  update('fogdrop-favicon', 'href', `branding/${name}.svg`);
  update('fogdrop-manifest', 'href', `manifest.${name}.json`);
})();
