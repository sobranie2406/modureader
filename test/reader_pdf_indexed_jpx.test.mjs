import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

const root = new URL('../assets/foliate-js/', import.meta.url);

// OpenJPEG, -F 16,4,1,<bits>,u -n 1, with indices 0–15 in each row.
const indexedJpx = {
  4: 'AAAADGpQICANCocKAAAAFGZ0eXBqcDIgAAAAAGpwMiAAAAAtanAyaAAAABZpaGRyAAAABAAAABAAAQMHAAAAAAAPY29scgEAAAAAABEAAACZanAyY/9P/1EAKQAAAAAAEAAAAAQAAAAAAAAAAAAAABAAAAAEAAAAAAAAAAAAAQMBAf9SAAwAAAABAAAEBAAB/1wABEAg/2QAJQABQ3JlYXRlZCBieSBPcGVuSlBFRyB2ZXJzaW9uIDIuNS40/5AACgAAAAAAJwAB/5PfIWARaUsQPxUrHrEG7RH1HtU3TB/yif9//9k=',
  8: 'AAAADGpQICANCocKAAAAFGZ0eXBqcDIgAAAAAGpwMiAAAAAtanAyaAAAABZpaGRyAAAABAAAABAAAQcHAAAAAAAPY29scgEAAAAAABEAAACyanAyY/9P/1EAKQAAAAAAEAAAAAQAAAAAAAAAAAAAABAAAAAEAAAAAAAAAAAAAQcBAf9SAAwAAAABAAAEBAAB/1wABEBA/2QAJQABQ3JlYXRlZCBieSBPcGVuSlBFRyB2ZXJzaW9uIDIuNS40/5AACgAAAAAAQAAB/5PfgXgRaUsTilZesGIgkJCOYb34CGEe0qAwLR9iObD82Ba6uE631tLq2Nvm+b5vm+b5v//Z',
};
const palette = Buffer.from(Array.from({length: 16}, (_, index) =>
  [index * 17, (15 - index) * 17, index * 7]).flat());

function buildIndexedPdf(bits) {
  const jpx = Buffer.from(indexedJpx[bits], 'base64');
  const draw = 'q 16 0 0 4 0 0 cm /Image Do Q';
  const objects = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Count 1 /Kids [3 0 R] >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 16 4] /Resources << /XObject << /Image 4 0 R >> >> /Contents 5 0 R >>',
    '<< /Type /XObject /Subtype /Image /Width 16 /Height 4' +
      ` /BitsPerComponent ${bits} /ColorSpace [/Indexed /DeviceRGB 15 <${palette.toString('hex')}>]` +
      ` /Filter /JPXDecode /Length ${jpx.length} >>\nstream\n${jpx.toString('latin1')}\nendstream`,
    `<< /Length ${draw.length} >>\nstream\n${draw}\nendstream`,
  ];
  let pdf = '%PDF-1.6\n';
  const offsets = [];
  for (const [index, object] of objects.entries()) {
    offsets.push(pdf.length);
    pdf += `${index + 1} 0 obj\n${object}\nendobj\n`;
  }
  const xref = pdf.length;
  const entries = offsets.map(offset => `${String(offset).padStart(10, '0')} 00000 n \n`).join('');
  pdf += `xref\n0 ${objects.length + 1}\n0000000000 65535 f \n${entries}` +
    `trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\nstartxref\n${xref}\n%%EOF\n`;
  return Array.from(Buffer.from(pdf, 'latin1'));
}

for (const [name, script] of [
  ['standard', 'src/vendor/pdfjs/pdf'],
  ['legacy', 'dist/pdf-legacy'],
]) {
  for (const bits of [4, 8]) {
    test(`${name} PDF.js resolves all palette indices in a ${bits}-bit JPEG 2000 image`, async () => {
      const context = vm.createContext({console, URL, URLSearchParams, setTimeout, clearTimeout,
        TextDecoder, TextEncoder, ReadableStream, structuredClone, pdfData: buildIndexedPdf(bits)});
      vm.runInContext('self = this; window = this;', context);
      for (const file of ['.js', '.worker.js'])
        vm.runInContext(fs.readFileSync(new URL(script + file, root), 'utf8'), context);
      const decoded = await vm.runInContext(`(async () => {
        const task = pdfjsLib.getDocument({data: new Uint8Array(pdfData), verbosity: 0});
        try {
          const pdf = await task.promise;
          const page = await pdf.getPage(1);
          const ops = await page.getOperatorList();
          const [imageId] = ops.argsArray[ops.fnArray.indexOf(pdfjsLib.OPS.paintImageXObject)];
          const image = await new Promise(resolve => page.objs.get(imageId, resolve));
          return image.data;
        } finally { await task.destroy(); }
      })()`, context);
      assert.deepEqual(Buffer.from(decoded), Buffer.concat(Array(4).fill(palette)));
    });
  }
}
