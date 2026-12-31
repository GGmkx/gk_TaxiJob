# gk_TaxiJob 導入手順

[English](README.en.md)

バージョン 1.0.1 / ライセンス GPL-3.0

タクシーの仕事スクリプト（QBCore / QBox 対応）。NPC客の送迎と、プレイヤー客への料金請求ができます。
距離と料金はサーバーが計算します。

## 1. 必要なもの

| 種類 | リソース |
|:--|:--|
| 必須 | `ox_lib` / OneSync |
| フレームワーク | `qb-core` または `qbx_core`（自動判定） |
| ラジアルメニュー | `qb-radialmenu` / `qbx_radialmenu`（なければ ox_lib 標準のラジアル、既定 Z キー） |
| 車の鍵（あれば自動で使用） | `qb-vehiclekeys` / `qbx_vehiclekeys` / `MrNewbVehicleKeys` / `wasabi_carlock` / `Renewed-Vehiclekeys` |
| 燃料（あれば自動で使用） | `ox_fuel` / `cdn-fuel` / `ps-fuel` / `lj-fuel` / `LegacyFuel` |

データベースの追加はありません。

## 2. 起動順（server.cfg）

```cfg
ensure ox_lib
ensure qb-core            # or qbx_core
ensure qb-radialmenu      # if you use it
ensure gk_TaxiJob         # 依存の後
```

- フォルダ名は `gk_TaxiJob` のまま使ってください（イベント名に使っています）。
- `qb-taxijob` を使っている場合は停止してください（同じラジアルメニューの項目に両方が反応し、営業所の場所も重なります）。

## 3. 職業

職業名は `taxi` です（`Config.Job` で変更）。QBCore には標準で入っています。

```
/setjob [ID] taxi 0
```

## 4. 遊び方

1. 地図の「タクシー営業所」で **[E]** → 出勤 → 車を借りる。1人1台で、壊れたり置いてきたりしたときは、もう一度借りると前の車は消えます。
2. 運転席に座り、ラジアルメニューから操作します。

| qb-radialmenu の項目 | ox_lib の項目 | 内容 |
|:--|:--|:--|
| Work → NPC Mission | NPC客 ON / OFF | ON の間、NPC客から呼び出しが来ます（最初の客はすぐ、2人目からは `Config.Npc.Wait` の秒数を待ちます） |
| Work → Start/Stop Meter | メーター ON / OFF | 開始すると、空車でも距離と料金が進みます。プレイヤー客が乗ると0から数え直すので、空車の走行分は請求されません。**停止すると、乗せた客への請求に進みます**（客がいなければそのまま終了） |
| Work → Show/Hide Meter | なし | メーターの表示を、自分の画面だけで出す・消す。開始前は0で表示され、作動中に消しても計算は続きます |
| 送迎を取り消す（送迎中だけ表示） | 送迎を取り消す | NPC客の送迎を中止します |

「Work」の3項目は `qb-radialmenu` に標準で入っているもので、編集は不要です。表示名を日本語にするときや、消してしまったとき、`Config.Job` を変えたときは、`qb-radialmenu/config.lua` の `Config.JobInteractions` を次のようにします（キーは職業名）。

```lua
['taxi'] = {
  { id = 'togglemeter', title = 'メーター表示', icon = 'eye-slash', type = 'client', event = 'qb-taxi:client:toggleMeter', shouldClose = false },
  { id = 'togglemouse', title = 'メーター開始/終了', icon = 'hourglass-start', type = 'client', event = 'qb-taxi:client:enableMeter', shouldClose = true },
  { id = 'npc_mission', title = 'NPC客 ON/OFF', icon = 'taxi', type = 'client', event = 'qb-taxi:client:DoTaxiNpc', shouldClose = true },
},
```

NPC客の送迎は次の流れです。

1. 地図のルートに従い、客の近くに停車する（25m以内で、客の頭上に赤いマークが出ます）。
2. 客の頭上に案内が出たら、**[E]（クラクション）** を鳴らして呼ぶと乗車する。
3. 目的地の**赤いマーク**の近くに停車し、**[E]（クラクション）** を鳴らすと、客が降りて運賃が入る。

プレイヤー客への請求は、メーターを停止すると始まります。

- 運転席に座った状態で停止します。
- 客が1人：すぐ請求します。
- 客が複数、または前の請求が未払い：請求する客を選びます。「請求せずに終了する」も選べます。
- 未払いの客に請求できるのは、1回の乗車で3回までです。
- 客の運賃が未精算のタクシーは、前の運転手が近くにいる間、ほかの運転手がメーターを動かせません。

プレイヤー客には画面中央に請求画面が出るので、「銀行で支払う」「現金で支払う」のどちらかを選びます。Esc で閉じると左のボタン（`AutoChargeOrder` の最初の口座、既定は銀行）を選んだことになります。選ばなかったときの動作は次の `Config.Billing` で決まります。

## 5. 主な設定（config.lua）

### 車両を追加する

`Config.Vehicles` に1行足します。サーバーにないモデルは、貸し出し一覧に出ません。

```lua
Config.Vehicles = {
  { model = 'taxi', label = 'Taxi', rental = true },
  { model = 'your_taxi', label = 'My Taxi', rental = true },      -- 営業所で貸し出す
  { model = 'stretch', label = 'Limousine', rental = false },     -- 貸し出さないが、所有車で営業できる
}
```

### 料金と通貨記号

| 項目 | 内容 |
|:--|:--|
| `Config.Currency` | 通貨記号（既定 `￥`）。メーター・請求・通知のすべてに反映 |
| `Config.Meter.Base` / `IncludedKm` / `PerKm` | 初乗り運賃 / 初乗りに含む距離（既定 `0.0`：走り始めるとすぐ上がる） / 以降の1kmあたり |
| `Config.Meter.Title` / `Position` | メーターの文字 / 表示位置（既定は右中央の `center-right`） |
| `Config.Npc.StopDistance` | 乗車・降車できる距離（m）。この距離に入ると案内が出ます |
| `Config.Npc.Tip` | NPC客のチップの確率と割合 |

運賃とチップは、全額が運転手の銀行口座に入ります。

### 自動引き落とし

```lua
Config.Billing = {
  Timeout = 30,                          -- 客が選べる秒数
  AutoCharge = true,                     -- 選ばない・残高不足のとき自動で引き落とす
  AutoChargeOrder = { 'bank', 'cash' },  -- 全額払える最初の口座から引く
}
```

- `AutoCharge = false` にすると引き落とさず、「未払い」として運転手に通知します。
- 対象は、運転手がメーターを動かしている間に実際に乗っていた客だけです。乗る前と降りた後の走行分は請求されません。途中から乗った客も、自分が乗ってからの距離だけです。
- 乗車した客には、自動で引き落とされることを通知します。

## 6. 文字・色を変える

- 文字：`locales/ja.lua` / `locales/en.lua`。言語は `Config.Locale`。`locales/xx.lua` を追加すれば別の言語も使えます（足りないキーは英語になります）。
- 色・大きさ：`web/style.css` 冒頭の `:root`。

## 7. 対応していない鍵・燃料スクリプトを使う

`bridge/vehicle.lua` の `keys` / `fuel` の表に1行足します。

## 8. テスト

料金計算の自己チェックです。配布用 zip には入っていません。[GitHub のリポジトリ](https://github.com/GGmkx/gk_TaxiJob)を取得し、Lua 5.4 で実行します。

```
lua tests/fare_test.lua
```

## 9. ライセンス

Copyright (C) 2026 gk_Reon

GPL-3.0 で公開しています。利用・改造・再配布は自由ですが、再配布するときは同じ GPL-3.0 にして、ソースコードも渡してください。無保証です。全文は [LICENSE](LICENSE) にあります。

営業所と NPC 地点の座標は [qb-taxijob](https://github.com/qbcore-fivem/qb-taxijob)（GPL-3.0）の値を使っています。
