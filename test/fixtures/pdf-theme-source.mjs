import {readFile} from 'node:fs/promises'

const uri = code => 'data:text/javascript;base64,' + Buffer.from(code).toString('base64')
const source = name => readFile(new URL(`../../assets/foliate-js/src/${name}.js`, import.meta.url), 'utf8')
const renderer = uri((await source('pdf-region-renderer'))
    .replace("'./document-regions.js'", JSON.stringify(uri(await source('document-regions'))))
    .replace("'./document-image-processing.js'", JSON.stringify(uri(await source('document-image-processing')))))
export const pdfThemeSource = uri((await source('pdf-page-theme'))
    .replace("'./pdf-region-renderer.js'", JSON.stringify(renderer)))
