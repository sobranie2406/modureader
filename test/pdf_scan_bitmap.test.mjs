import test from 'node:test'
import assert from 'node:assert/strict'
import {readFile} from 'node:fs/promises'
import {runInNewContext} from 'node:vm'

const worker = await readFile(new URL('../assets/foliate-js/src/vendor/pdfjs/pdf.worker.js', import.meta.url), 'utf8')
const method = worker.slice(worker.indexOf('  async createScanBitmap('), worker.indexOf('  async createImageData(forceRGBA'))
class JpegStream { bytes = new Uint8Array([255,216]) }
const decode = runInNewContext('({' + method + '}).createScanBitmap', {
    Blob, _jpeg_stream: {JpegStream},
    createImageBitmap(blob, {resizeWidth, resizeHeight}) {
        assert.equal(blob.type, 'image/jpeg')
        if (!blob.size) throw Error('unsupported JPEG')
        return {width:resizeWidth, height:resizeHeight}
    },
})
const scan = () => ({image:new JpegStream(), width:4000, height:3000, bpc:8, colorSpace:{name:'DeviceRGB'}})

test('only opaque soft masks may take the native JPEG path', async () => {
    const page = scan()
    const bytes = new Uint8Array(page.width * page.height).fill(255)
    page.smask = {...scan(), colorSpace:{name:'DeviceGray'}, getImageBytes: () => bytes}
    const result = await decode.call(page,2048)
    assert.deepEqual([result.width,result.height],[2048,1536])
    bytes[bytes.length-1] = 254
    assert.equal(await decode.call(page,2048), null)
})

test('unsupported JPEGs, masks and custom colour processing stay on PDF.js', async () => {
    for (const change of [{mask:{}}, {colorSpace:{name:'DeviceCMYK'}}, {needsDecode:true}, {bpc:4},
        {width:300}, {image:{}},
        {image:Object.assign(new JpegStream(), {bytes:Uint8Array.of(255,216,255,224,0,2,255,225)})},
        {image:Object.assign(new JpegStream(), {params:new Map([['ColorTransform',0]])})},
        {image:Object.assign(new JpegStream(), {bytes:new Uint8Array()})}])
        assert.equal(await decode.call({...scan(),...change},2048), null)
})
