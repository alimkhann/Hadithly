window.HADITHLY_WAITLIST = {
  enabled: location.hostname === 'hadithly.app',
  endpoint: 'https://hadithly-waitlist.alimkhan-ergebayev.workers.dev/waitlist/join',
  turnstileSiteKey: '0x4AAAAAAG13RUDhtxZ8huq6'
};

if (['localhost','127.0.0.1','[::1]'].includes(location.hostname)) {
  window.HADITHLY_WAITLIST = {enabled:true,preview:true,simulate:true,endpoint:'/waitlist/preview'};
}
