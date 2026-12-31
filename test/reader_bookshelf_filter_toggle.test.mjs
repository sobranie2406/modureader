import test from 'node:test'
import assert from 'node:assert/strict'
import {readFile} from 'node:fs/promises'

test('bookshelf status filter bar can be hidden from preferences', async () => {
  const read = (path) => readFile(new URL(`../${path}`, import.meta.url), 'utf8')
  assert.match(await read('lib/page/home_page/bookshelf_page.dart'),
    /Prefs\(\)\.showReadingStatusFilter/)
  assert.match(await read('lib/config/shared_preference_provider.dart'),
    /bool get showReadingStatusFilter/)
  assert.match(await read('lib/page/settings_page/appearance.dart'),
    /show-reading-status-filter/)
})
