# SYNC_KeyMouse の配布ZIP

`make_release_zip.bat` は `SYNC_KeyMouse.auf2` を `SYNC_KeyMouse.zip` に梱包し、同じ本体の XXH3-128 を `SYNC_KeyMouse.catalog.json` の末尾バージョンへ記録します。

本体の既定の参照先は `C:\ProgramData\aviutl2\Plugin\SYNC_KeyMouse` です。ハッシュ計算に [xxHash v0.8.4 の Windows 版](https://github.com/Cyan4973/xxHash/releases/tag/v0.8.4) の `xxhsum.exe` を使います。`Win64\Dependencies\xxHash-0.8.4\xxhsum.exe` または PATH 上に配置できます。

```bat
Setup\make_release_zip.bat
```

別の場所に置いた本体や xxhsum を指定する場合は次のように実行します。

```bat
Setup\make_release_zip.bat -ReleaseDirectory "D:\Release\SYNC_KeyMouse" -XxhsumPath "D:\Tools\xxhsum.exe"
```

ZIP の最上位は `SYNC_KeyMouse` です。本体、README、ライセンス、共通部品の案内、README の見本画像が入ります。カタログのインストール・アンインストール対象は製品専用の `SYNC_KeyMouse` フォルダーです。
