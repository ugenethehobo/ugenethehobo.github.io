// Contrail web settings.
// relayUrl: the address of your Vercel relay (see relay/README in the main README).
// Leave it empty to run in "direct" mode, where the browser calls the community networks itself.
// You can also set it at runtime in Data sources, or with ?relay=https://... in the page address.
export const CONFIG = {
  relayUrl: 'https://contrail-relay.vercel.app',
  pollMs: 3000,
  staleMs: 75000,
  defaultView: { lat: 40.7, lon: -73.9, zoom: 7 },
};
