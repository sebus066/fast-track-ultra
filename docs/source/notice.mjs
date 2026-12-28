// Fabrique la notice PDF à partir de notice.html. Usage : make notice (Node 22 et Google Chrome).
import { writeFile } from 'node:fs/promises';
import { ouvrirChrome } from './chrome.mjs';
const ici = nom => new URL(nom, import.meta.url), c = await ouvrirChrome();
try {
  await c.taille(794, 1123, 1);
  await c.aller(ici('notice.html').href);
  const marges = await c.js('marges');
  console.log('Place libre en bas de page (mm) :', marges.map(([p, m]) => `p${p} ${m}`).join(', '));
  const { data } = await c.cdp('Page.printToPDF', { printBackground: true, preferCSSPageSize: true, generateTaggedPDF: true, generateDocumentOutline: true });
  await writeFile(ici('../Notice-Fast-Track-Ultra.pdf'), Buffer.from(data, 'base64'));
  if (marges.some(([, m]) => m < 3)) { console.error('Une page déborde.'); process.exitCode = 1; }
} finally { await c.fermer(); }
