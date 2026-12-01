# stamp-cruise: iOS 実装品質

確認すること:
- Swift 6 の strict concurrency で警告・データ競合の恐れが無いか（MainActor の境界、Sendable）
- ロジックが View に入り込んでいないか（StampCore に置いて swift test で検証できる形か）
- iOS 26 の API を正しく使っているか（Liquid Glass は標準部品優先、`glassEffect` はコントロール層だけ、ガラスの上にガラスを重ねていないか、`GlassEffectContainer` でまとめているか）
- 楽観更新の失敗時に表示が元に戻るか。二度押しで二重送信しないか（client_id の再利用）
- アクセシビリティ（Dynamic Type、VoiceOver ラベル、コントラスト）
- RealityKit: 同時表示数・テクスチャサイズ・毎フレームの割り当てが A15 / 60Hz で重くならないか
- 秘密情報（service_role key など）をバンドルに含めていないか。anon key と URL は設定ファイル経由か

扱わないこと: 仕様の解釈、サーバー側の RLS。
