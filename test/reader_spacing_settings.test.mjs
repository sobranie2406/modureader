import test from 'node:test'
import assert from 'node:assert/strict'
import {readFile} from 'node:fs/promises'

const read = (path) => readFile(new URL(`../${path}`, import.meta.url), 'utf8')

test('reading line height allows values below 1 in both reader styles', async () => {
  assert.match(await read('assets/foliate-js/src/book.js'),
    /Math\.max\(0\.8, requestedLineHeight\)/)
  assert.match(await read('lib/models/css_visual_style.dart'),
    /'lineHeight': \(0\.8, 3\)/)
  assert.match(await read('lib/widgets/reading_page/style_widget.dart'),
    /min: _document \? 1\.2 : 0\.8/)
})

test('chapter heading spacing is configurable and reaches the reader CSS', async () => {
  const book = await read('assets/foliate-js/src/book.js')
  assert.match(book, /headingSpacing: style\.headingSpacing/)
  assert.match(book, /margin-block-start: \$\{headingGap\}em !important;/)
  assert.match(book, /margin-block-end: \$\{headingGap\}em !important;/)

  const model = await read('lib/models/book_style.dart')
  assert.match(model, /this\.headingSpacing = 0\.5/)
  assert.match(model, /'headingSpacing': headingSpacing/)

  assert.match(
      await read('lib/widgets/reading_page/more_settings/style_settings.dart'),
      /reader-heading-spacing/)
  for (const finalPath of [
    'lib/page/book_player/epub_player.dart',
    'lib/utils/webView/gererate_url.dart',
    'lib/utils/webView/webview_initial_variable.dart',
  ]) {
    assert.match(await read(finalPath), /headingSpacing/, finalPath)
  }
})
