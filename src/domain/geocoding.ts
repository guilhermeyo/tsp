/**
 * City search, the one thing the weather widget cannot work out on its own.
 *
 * The widget fetches its forecast itself, in Swift, from WeatherKit. It never
 * asks anyone where it is: there is no CoreLocation anywhere and no location
 * permission in the app. The coordinates come from here instead, chosen once
 * by the user and stored in `weather` inside the shared config.
 *
 * Apple Maps does the searching, through the native module, in two steps:
 * `searchPlaces` lists candidates with no coordinates, and `resolvePlace` turns
 * the one the user taps into a place. See `CitySearch.swift` for why it is two.
 * No request leaves JavaScript itself; MapKit makes them, as Apple's own apps
 * do.
 */

import { LauncherNative } from '../../modules/launcher-native';

/** One row of the result list, before it is resolved. */
export interface PlaceCandidate {
  /** Opaque, and only good for `resolvePlace` in this run of the app. */
  id: string;
  title: string;
  /** Region and country, so two cities with one name are told apart. */
  subtitle: string;
}

/** A chosen place, ready to be stored. */
export interface ResolvedPlace {
  name: string;
  latitude: number;
  longitude: number;
}

/**
 * WHY THIS IS NOT JUST `PlaceCandidate[]`.
 *
 * An empty array would collapse two states the user needs told apart: a city
 * that does not exist, and a network that is not there. Reporting both as "no
 * results" is exactly the silent failure this repo keeps paying for elsewhere,
 * so the caller gets the difference and says it out loud.
 */
export type SearchOutcome = { status: 'ok'; places: PlaceCandidate[] } | { status: 'failed' };

export type ResolveOutcome = { status: 'ok'; place: ResolvedPlace } | { status: 'failed' };

const FAILED = { status: 'failed' } as const;

function parseJSON(json: string): Record<string, unknown> | null {
  try {
    const value: unknown = JSON.parse(json);
    return typeof value === 'object' && value !== null ? (value as Record<string, unknown>) : null;
  } catch {
    return null;
  }
}

/** The module's search answer. Anything that is not a clear "ok" is a failure. */
export function parseSearch(json: string): SearchOutcome {
  const payload = parseJSON(json);
  if (payload?.status !== 'ok' || !Array.isArray(payload.places)) return FAILED;

  const places: PlaceCandidate[] = [];
  for (const entry of payload.places) {
    if (typeof entry !== 'object' || entry === null) continue;
    const { id, title, subtitle } = entry as Record<string, unknown>;
    // One unusable row drops itself rather than the whole list.
    if (typeof id !== 'string' || id === '' || typeof title !== 'string' || title.trim() === '') continue;
    places.push({ id, title, subtitle: typeof subtitle === 'string' ? subtitle : '' });
  }
  return { status: 'ok', places };
}

/** The module's resolve answer. Coordinates out of range are no place at all. */
export function parseResolve(json: string): ResolveOutcome {
  const payload = parseJSON(json);
  if (payload?.status !== 'ok' || typeof payload.place !== 'object' || payload.place === null) {
    return FAILED;
  }
  const { name, latitude, longitude } = payload.place as Record<string, unknown>;
  if (typeof name !== 'string' || name.trim() === '') return FAILED;
  if (typeof latitude !== 'number' || !Number.isFinite(latitude) || Math.abs(latitude) > 90) return FAILED;
  if (typeof longitude !== 'number' || !Number.isFinite(longitude) || Math.abs(longitude) > 180) {
    return FAILED;
  }
  return { status: 'ok', place: { name: name.trim(), latitude, longitude } };
}

/**
 * Searches for a city by name. Never throws: every failure arrives as
 * `{ status: 'failed' }`, including a timeout and a module that rejects.
 */
export async function searchPlaces(query: string): Promise<SearchOutcome> {
  const name = query.trim();
  if (name === '') return { status: 'ok', places: [] };
  try {
    return parseSearch(await LauncherNative.searchPlacesJSON(name));
  } catch {
    return FAILED;
  }
}

/** Never throws, like `searchPlaces`. */
export async function resolvePlace(id: string): Promise<ResolveOutcome> {
  try {
    return parseResolve(await LauncherNative.resolvePlaceJSON(id));
  } catch {
    return FAILED;
  }
}
