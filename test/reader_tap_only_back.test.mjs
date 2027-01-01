import test from 'node:test'
import assert from 'node:assert/strict'
import {readFile} from 'node:fs/promises'

test('tap-only page turning blocks system back-swipe exits', async () => {
  const page = await readFile(
    new URL('../lib/page/reading_page.dart', import.meta.url), 'utf8')
  assert.match(page, /PopScope\(/)
  assert.match(page, /canPop: !AnxPlatform\.isMobile \|\| !_stylePrefs\.tapOnlyPageTurn/)
  assert.match(page, /listenable: Prefs\(\)/)
})
