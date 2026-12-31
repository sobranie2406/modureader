import test from 'node:test'
import assert from 'node:assert/strict'
import {readFile, readdir} from 'node:fs/promises'
import {runInNewContext} from 'node:vm'

const read = (path) => readFile(new URL(`../${path}`, import.meta.url), 'utf8')

test('background fit supports Windows-style contain without stretching or cropping', async () => {
  const source = await read('assets/foliate-js/src/paginator.js')
  const start = source.indexOf('const getBackground = (bgimgUrl)')
  const end = source.indexOf('const makeMarginals')
  const {applyBackground} = runInNewContext(
    source.slice(start, end) + '\n({applyBackground})')
  const fit = (value) => {
    const el = {style: {}}
    applyBackground(el, 'bg.jpg', 0, 1, value)
    return el.style.backgroundSize
  }
  assert.equal(fit('cover'), 'cover')
  assert.equal(fit('contain'), 'contain')
  assert.equal(fit('stretch'), '100% 100%')

  assert.match(await read('lib/enums/bgimg_fit.dart'), /contain\('contain'\)/)
  assert.match(await read('lib/widgets/reading_page/widgets/bgimg_selector.dart'),
    /BgimgFitEnum\.contain[\s\S]*?readingPageStyleBgimgFitContain/)
  assert.match(await read('lib/widgets/reading_page/document_reader_surface.dart'),
    /BgimgFitEnum\.contain => BoxFit\.contain/)
})

test('every localization catalog defines the contain fit label', async () => {
  const files = (await readdir(new URL('../lib/l10n/', import.meta.url)))
      .filter((file) => file.endsWith('.arb'))
  assert.ok(files.length > 0)
  for (const file of files) {
    const arb = JSON.parse(await read(`lib/l10n/${file}`))
    assert.equal(typeof arb.readingPageStyleBgimgFitContain, 'string', file)
  }
})
