// The weather. Pure parsing functions, for node --test.
// Open-Meteo is free, needs no key, and gets only the rounded coordinates.

export const weatherUrl = (lat, lon) => `https://api.open-meteo.com/v1/forecast?latitude=${lat}&longitude=${lon}&current=temperature_2m,weather_code,is_day&daily=temperature_2m_max,temperature_2m_min,precipitation_probability_max&timezone=auto&forecast_days=1`;

const num = (x) => (x == null || x === '' || !Number.isFinite(Number(x)) ? null : Number(x));

// location.json, written by the app: the place it found or the city that was chosen. null: no place, so no weather.
export function weatherPlace(loc) {
  if (!Number.isFinite(loc?.lat) || !Number.isFinite(loc?.lon)) return null;
  return { lat: Math.round(loc.lat * 10) / 10, lon: Math.round(loc.lon * 10) / 10 };
}

export function parseWeather(j) {
  const tempC = num(j?.current?.temperature_2m);
  if (tempC == null) return null;
  const d = j.daily;
  return {
    tempC, weatherCode: num(j.current.weather_code), isDay: num(j.current.is_day),
    maxC: num(d?.temperature_2m_max?.[0]), minC: num(d?.temperature_2m_min?.[0]), rain: num(d?.precipitation_probability_max?.[0]),
  };
}

// An answer replaces the values and a failed request keeps the last ones, unless they are from another place.
export function nextWeather(prev, place, weather, now) {
  const at = place && `${place.lat},${place.lon}`;
  const out = { version: 3, place: at, updatedAt: new Date(now).toISOString() };
  for (const k of ['tempC', 'weatherCode', 'isDay', 'maxC', 'minC', 'rain']) {
    out[k] = weather ? { value: weather[k] } : (at && prev?.place === at && prev[k]) || { value: null };
  }
  return out;
}
