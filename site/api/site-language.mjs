import {languageSuggestions,prefersCountryLanguage} from '../locale-policy.mjs';

export default function siteLanguage(req, res) {
  res.setHeader('Cache-Control','private, no-store');
  if (req.method !== 'GET') return res.status(405).end();
  const country=req.headers['x-vercel-ip-country'];
  const suggestions=languageSuggestions(country,req.headers['accept-language']);
  return res.status(200).json({
    language:suggestions[0]??null,suggestions,countryFirst:prefersCountryLanguage(country)
  });
}
