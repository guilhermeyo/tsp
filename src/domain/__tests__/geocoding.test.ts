import { LauncherNative } from '../../../modules/launcher-native';
import { parseResolve, parseSearch, resolvePlace, searchPlaces } from '../geocoding';

/**
 * City search answers in two steps through Apple Maps, and both answers cross
 * the bridge as JSON. What reaches these parsers in practice is a "failed"
 * status or a rejected promise far more often than a malformed body, and the
 * screen must say "no network" for those, never "no such city".
 */
const search = jest.mocked(LauncherNative.searchPlacesJSON);
const resolve = jest.mocked(LauncherNative.resolvePlaceJSON);

afterEach(() => {
  jest.clearAllMocks();
});

describe('parseSearch', () => {
  it('reads the candidates', () => {
    expect(
      parseSearch(
        JSON.stringify({
          status: 'ok',
          places: [
            { id: '1', title: 'Joinville - SC', subtitle: 'Brasil' },
            { id: '2', title: 'Joinville', subtitle: 'França' },
          ],
        })
      )
    ).toEqual({
      status: 'ok',
      places: [
        { id: '1', title: 'Joinville - SC', subtitle: 'Brasil' },
        { id: '2', title: 'Joinville', subtitle: 'França' },
      ],
    });
  });

  it('keeps "no such city" an answer, distinct from a failure', () => {
    expect(parseSearch('{"status":"ok","places":[]}')).toEqual({ status: 'ok', places: [] });
  });

  it.each([
    ['a failed status', '{"status":"failed"}'],
    ['no status', '{"places":[]}'],
    ['places that are not a list', '{"status":"ok","places":"Joinville"}'],
    ['not JSON', '<html>'],
    ['an empty body', ''],
  ])('is a failure for %s', (_case, json) => {
    expect(parseSearch(json)).toEqual({ status: 'failed' });
  });

  it('drops a row it cannot show or resolve, and keeps the rest', () => {
    const outcome = parseSearch(
      JSON.stringify({
        status: 'ok',
        places: [{ id: '', title: 'x' }, { id: '2', title: '  ' }, { title: 'no id' }, null, { id: '5', title: 'Lisboa' }],
      })
    );
    expect(outcome).toEqual({ status: 'ok', places: [{ id: '5', title: 'Lisboa', subtitle: '' }] });
  });
});

describe('parseResolve', () => {
  it('reads the place', () => {
    expect(
      parseResolve('{"status":"ok","place":{"name":" Joinville ","latitude":-26.3159916,"longitude":-48.8529781}}')
    ).toEqual({ status: 'ok', place: { name: 'Joinville', latitude: -26.3159916, longitude: -48.8529781 } });
  });

  it.each([
    ['a failed status', '{"status":"failed"}'],
    ['no place', '{"status":"ok"}'],
    ['no name', '{"status":"ok","place":{"latitude":1,"longitude":2}}'],
    ['a latitude off the planet', '{"status":"ok","place":{"name":"x","latitude":91,"longitude":2}}'],
    ['a longitude off the planet', '{"status":"ok","place":{"name":"x","latitude":1,"longitude":-181}}'],
    ['a coordinate as text', '{"status":"ok","place":{"name":"x","latitude":"1","longitude":2}}'],
    ['not JSON', 'nope'],
  ])('is a failure for %s', (_case, json) => {
    expect(parseResolve(json)).toEqual({ status: 'failed' });
  });
});

describe('searchPlaces', () => {
  it('asks nothing for a blank query', async () => {
    await expect(searchPlaces('   ')).resolves.toEqual({ status: 'ok', places: [] });
    expect(search).not.toHaveBeenCalled();
  });

  it('asks for the trimmed name', async () => {
    search.mockResolvedValueOnce('{"status":"ok","places":[]}');
    await searchPlaces('  Lisboa ');
    expect(search).toHaveBeenCalledWith('Lisboa');
  });

  it('reports a rejected call as a failure, never as no results', async () => {
    search.mockRejectedValueOnce(new Error('bridge'));
    await expect(searchPlaces('Lisboa')).resolves.toEqual({ status: 'failed' });
  });
});

describe('resolvePlace', () => {
  it('reports a rejected call as a failure', async () => {
    resolve.mockRejectedValueOnce(new Error('bridge'));
    await expect(resolvePlace('1')).resolves.toEqual({ status: 'failed' });
  });

  it('passes the id the search gave', async () => {
    resolve.mockResolvedValueOnce('{"status":"failed"}');
    await resolvePlace('7');
    expect(resolve).toHaveBeenCalledWith('7');
  });
});
