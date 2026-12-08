# Third-party notices

## Hex

Dictate's keyboard typing model (`Packages/TypingModel`: the decoders, `en.hextm` and `en.spellings`) is copied from Hex, https://github.com/anomalyco/hex, under the MIT License:

```
MIT License

Copyright (c) 2026 Christopher Langton

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

The English model's data, as Hex acknowledges it (from Hex's `ios/docs/acknowledgements.md`):

- **Google Books Ngram data:** Spatial autocorrect's word and word-pair frequencies,
  German's capitalisation shares and French's list of words outside its model come from the Google Books Ngram Viewer data, version 3
  (2020), by Google, licensed under
  [Creative Commons Attribution 3.0](https://creativecommons.org/licenses/by/3.0/). Counts
  are summed over 1980–2019 and kept only for words in the lists below.
- **SCOWL:** English words are checked against SCOWL (Spell Checker Oriented Word Lists)
  and VarCon by Kevin Atkinson, sizes up to 70 (<http://wordlist.aspell.net/>). Copyright
  2000-2018 by Kevin Atkinson. Permission to use, copy, modify, distribute and sell these
  word lists, the associated scripts, the output created from the scripts, and its
  documentation for any purpose is hereby granted without fee, provided that the above
  copyright notice appears in all copies and that both that copyright notice and this
  permission notice appear in supporting documentation. Kevin Atkinson makes no
  representations about the suitability of this array for any purpose. It is provided
  "as is" without express or implied warranty. SCOWL's inflections come from WordNet 1.6,
  Copyright 1997 by Princeton University, all rights reserved, provided "as is" without
  warranties (the full notice is in the app); its other sources are public domain.


## Unicode emoji data

The emoji index (`Packages/TypingModel/Sources/TypingModel/Resources/emoji-index-en.txt`, built by Hex from Unicode's emoji-test.txt 18.0 and CLDR 49) is under the Unicode License v3; the full text is in `Packages/TypingModel/Sources/TypingModel/Resources/LICENSE-Unicode.txt`.

## S1-mini by Superwhisper

One of the two cleanup models Dictate can download is S1-mini by Superwhisper, https://huggingface.co/superwhisper/s1-mini, in the MLX 4-bit conversion at https://huggingface.co/mlx-community/S1-mini-MLX-4bit. The weights are not in this repository or in the app: the app fetches them from Hugging Face when you tap Download in Settings. The model is under the Apache License 2.0 with one additional term, quoted from its LICENSE file:

> any use, distribution, or integration of this model, whether unmodified or as part of a derivative work or product, must continue to identify it by its original name, "S1-mini" by "Superwhisper", using that exact capitalization, regardless of any other name under which the model or a product incorporating it is marketed or distributed.

S1-mini is fine-tuned from Qwen3-0.6B (Apache License 2.0).
