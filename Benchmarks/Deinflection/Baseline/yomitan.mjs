// External adapter. The unmodified upstream modules live in the evaluation cache.
import fs from 'node:fs';
import {japaneseTransforms} from '../.cache/yomitan/ext/js/language/ja/japanese-transforms.js';
import {LanguageTransformer} from '../.cache/yomitan/ext/js/language/language-transformer.js';

const engine = new LanguageTransformer();
engine.addDescriptor(japaneseTransforms);
const terms = fs.readFileSync(process.argv[2], 'utf8').trimEnd().split('\n');
if (process.argv[3] === '--time') {
  const batches = Array.from({length: 9}, () => []);
  terms.forEach((term, i) => batches[i % 9].push(term));
  for (const batch of [...batches, ...Array(7).fill(terms)]) {
    const start = process.hrtime.bigint();
    let count = 0;
    for (const term of batch) count += [...engine.transform(term)].length;
    console.log(Number(process.hrtime.bigint() - start), count, batch.length);
  }
} else {
  const flags = Object.fromEntries(['v1', 'v5', 'vs', 'vk', 'vz', 'adj-i'].map(
    pos => [pos, engine.getConditionFlagsFromPartsOfSpeech([pos])]
  ));
  const results = Object.fromEntries(terms.map(term => [
    term, [...engine.transform(term)].map(({text, conditions}) => [
      text, text === term && conditions === 0 ? null : conditions,
    ]),
  ]));
  fs.writeFileSync(process.argv[3], JSON.stringify({flags, results}));
}
