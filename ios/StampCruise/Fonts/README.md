# M PLUS Rounded 1c（Bold・ExtraBold）

アプリの文字に使うフォント。D-504・D-505・D-309。SIL Open Font License 1.1。

- 取得元: github.com/google/fonts の 38f49ace70adb7c6cfa5953562eba3fd59a01cb7
- フォントの場所: ofl/mplusrounded1c（MPLUSRounded1c-Bold.ttf・MPLUSRounded1c-ExtraBold.ttf）
- ライセンス本文の場所: 同じ版の ofl/mplus1p/OFL.txt（mplusrounded1c のフォルダには本文が無い）
- OFL.txt は、その本文の 1 行目だけを替えて置いた。ほかは一字も変えていない
  - 替える前: `Copyright 2016 The M+ Project Authors.`
  - 替えた後: `Copyright 2016 The Rounded M+ Project Authors.`
- 著作権の行は、Bold と ExtraBold の両方のフォントの中の記録（name ID 0）と同じ: `Copyright 2016 The Rounded M+ Project Authors.`
- Reserved Font Name の記載は、どちらのフォントの中の記録にも無い
- コードで使う名前（PostScript 名）: RoundedMplus1c-Bold・RoundedMplus1c-ExtraBold
- sha256（SHA256SUMS と同じ）:
  - MPLUSRounded1c-Bold.ttf: c698330e24aadd0da80cab1f321eee9c052d41b66ef84e7e5379e81fb084a890
  - MPLUSRounded1c-ExtraBold.ttf: 990f04475a93ef0c7a3fadbaa3307d449172c75ca7c0f9bd754c614b93190e15

アプリの中に入れるのは 2 つの .ttf と OFL.txt だけ。README.md と SHA256SUMS は入れない（ios/project.yml で除外）。
