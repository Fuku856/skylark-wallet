# Skylark Wallet 開発メモ

## ブランチ運用

- 作業ブランチの PR は、まず **`dev`** に向けて作成する（`main` に直接向けない）。
- `dev` に入った変更でベータ版をビルドし、確認できたら `dev` から `main` にマージする。
- 細かい単位で PR を分けてよい。

## リリース

- GitHub でリリースを公開すると `.github/workflows/release.yml` が動く。リリースのタグが指すコミットから署名付き APK をビルドしてリリースに添付し、`ios/project.yml` がある場合は並列で無署名 IPA（`skylark-wallet_<タグ>.ipa`）もビルドして添付する。またリリースノート（Claude の要約 + What's Changed）で本文を上書きする。
- タグは、プレリリース（ベータ）なら `dev`、正式版なら `main` に入っているコミットに打つ（リリース作成画面の Target をそのブランチにする）。違うブランチのコミットだとビルドを中止する。
- 署名用の Secret（KEYSTORE_BASE64 / KEYSTORE_PASSWORD / KEY_ALIAS / KEY_PASSWORD）は `scripts/setup-release-secrets.ps1` で登録する。
- PR タイトルはそのまま What's Changed に載るので、`feat:` / `fix:` などの接頭辞を付け、内容が分かる日本語にする。

## ビルド・確認

### Android

```sh
./gradlew :app:testDebugUnitTest
./gradlew :app:lintDebug
./gradlew :app:assembleDebug
```

### iOS

macOS 環境では `ios/` 配下で XcodeGen を使ってプロジェクトを生成し、`xcodebuild` でビルド・テストする（Windows 等では PR 作成時に `.github/workflows/ios-ci.yml` が自動実行される）。

```sh
cd ios
xcodegen generate
# -destination の name には利用可能な iOS 18 以降のシミュレータ名を指定
xcodebuild test -project SkylarkWallet.xcodeproj -scheme SkylarkWallet -destination 'platform=iOS Simulator,name=iPhone 16'
```

- テストのメソッド名は Android / iOS ともに ASCII にする（日本語名だと、ロケールによってはクラスファイルのパスでビルドが失敗する）。
