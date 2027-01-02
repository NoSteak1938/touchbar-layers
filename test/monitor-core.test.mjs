import { test } from 'node:test';
import assert from 'node:assert/strict';
import { weatherPlace, parseWeather, nextWeather } from '../lib/monitor-core.mjs';

test('weather: parsing', () => {
  const daily = { temperature_2m_max: [28.4], temperature_2m_min: [18], precipitation_probability_max: [10] };
  assert.deepEqual(parseWeather({ current: { temperature_2m: 23, weather_code: 0, is_day: 0 }, daily }), { tempC: 23, weatherCode: 0, isDay: 0, maxC: 28.4, minC: 18, rain: 10 });
  assert.equal(parseWeather({ current: { temperature_2m: 33.1 } }).maxC, null);
  assert.equal(parseWeather({ current: {} }), null);
  assert.equal(parseWeather(null), null);
});

test('the place: none without a file, and never an invented one', () => {
  assert.deepEqual(weatherPlace({ lat: -23.5475, lon: -46.636, at: '2020-01-01T00:00:00Z', source: 'city' }), { lat: -23.5, lon: -46.6 });
  for (const loc of [null, {}, { lat: null, lon: 1 }, { lat: '1', lon: 1 }]) assert.equal(weatherPlace(loc), null);
});

test('weather: a failed request keeps the values, no place or another one clears them', () => {
  const here = { lat: 1, lon: 2 };
  const ok = nextWeather(null, here, { tempC: 0, weatherCode: 1, isDay: 1, maxC: 5, minC: -1, rain: 0 }, 0);
  assert.equal(ok.tempC.value, 0);
  assert.equal(nextWeather(ok, here, null, 1).maxC.value, 5);
  assert.equal(nextWeather(ok, { lat: 1, lon: 3 }, null, 1).tempC.value, null);
  assert.equal(nextWeather(ok, null, null, 1).tempC.value, null);
});
