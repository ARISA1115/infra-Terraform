# Infrastructure as Code using Terraform

本リポジトリは、AWS上のWebアプリケーションインフラ（ECS + RDS + ALB + S3 + CloudFrontなど）をTerraformで構築・管理するためのコード群です。

## アーキテクチャ概要

- **フロントエンド**: S3 + CloudFront (saburo.xyz)
- **バックエンド**: ECS Fargate + ALB (api.saburo.xyz)
- **データベース**: RDS MySQL 8.0
- **監視**: CloudWatch Logs + Datadog
- **自動化**: Lambda + EventBridge (定期タスク実行)

## 前提条件

このTerraformコードを実行するには、以下のツールがインストールされている必要があります。

- Terraform v1.0.x 以上（`terraform --version` で確認可能）
- AWS CLI v2（`aws configure` 済み）
- zip コマンド（Lambdaパッケージ作成用）
- make コマンド（Makefile利用のため）

また、実行者には以下のAWS IAM権限が必要です：

- `ec2:*`, `iam:*`, `ecs:*`, `rds:*`, `cloudwatch:*`, `logs:*`, `secretsmanager:*` など

## ディレクトリ構成

```css
infra-Terraform/
├── main.tf                # Terraform設定（エントリーポイント）
├── provider.tf            # AWSプロバイダー設定
├── variables.tf           # 変数定義
├── outputs.tf             # 出力値定義
│
├── network.tf             # ネットワーク関連（VPC/Subnet/Gateway/Route/SG/Endpoints）
├── compute.tf             # コンピュートリソース（ECS/ALB/Auto Scaling）
├── database.tf            # データベース（RDS）
├── iam.tf                 # IAMロールとポリシー
├── observability.tf       # 監視・ログ（CloudWatch Logs）
├── lambda.tf              # Lambda関数とEventBridge
├── frontend.tf            # フロントエンド配信（S3/CloudFront/Route53）
│
├── lambda/
│   ├── ecs_runtask.py     # Lambda関数のPythonコード
│   └── ecs_runtask.zip    # デプロイ用ZIP（自動生成）
│
├── Makefile               # 実行コマンド管理
├── zip_lambda.sh          # Lambda ZIP作成スクリプト
├── .gitignore             # Git追跡除外
└── README.md              # 本ファイル
```

### ファイル責務

| ファイル名 | 責務 |
|-----------|------|
| `network.tf` | VPC、サブネット、IGW、NAT Gateway、ルートテーブル、セキュリティグループ、VPCエンドポイント |
| `compute.tf` | ECS（クラスター、タスク定義、サービス）、ALB、Auto Scaling |
| `database.tf` | RDS（インスタンス、サブネットグループ） |
| `iam.tf` | ECS用/Lambda用 IAMロールとポリシー |
| `observability.tf` | CloudWatch Logsグループ |
| `lambda.tf` | Lambda関数、EventBridge、Lambda Permission |
| `frontend.tf` | S3バケット（frontend/maintenance）、CloudFront、Route53 |

## セットアップ手順

```bash
# Lambda ZIPの作成
make zip

# Terraformの初期化
make init

# 構文チェックおよび内部一貫性の検証
make validate

# 差分の確認（plan出力）
make plan

# リソースの作成・変更（apply）
make apply

# すべてのリソースを削除（destroy）＋ZIPクリーン
make destroy
```

一括で構築する場合は `make all` を使うこともできます：

```bash
make all
```

## シークレット管理

データベース接続情報やAPIキーなどの機密情報は、**AWS Secrets Manager** で安全に管理しています。

### 管理している代表的なシークレット例

- `DATABASE_URL`：RDS接続用のURL
- `SECRET_KEY`：アプリケーションで使用する秘密鍵（FastAPIなど）
- `OPENAI_API_KEY`：OpenAI API連携用のキー
- `DD_API_KEY`：Datadog API キー

これらは Terraform を通じて ECS タスク定義や Lambda に環境変数として注入されています。

## リファクタリング(実施日：2025/11/23~2025/11/24)

責務分離の原則に基づき、ファイル構成を整理しました：

- **Before**: 23ファイル（細かく分割されすぎ）
- **After**: 11ファイル（レイヤー別に責務を明確化）

#### 変更内容

1. ネットワーク関連7ファイル → `network.tf` 1ファイルに統合
2. ECS/ALB関連2ファイル → `compute.tf` 1ファイルに統合
3. IAMリソースを `iam.tf` に集約
4. フロントエンド関連4ファイル → `frontend.tf` 1ファイルに統合
5. Lambda/EventBridge → `lambda.tf` に統合
6. 監視リソースを `observability.tf` に分離

**メリット**:
- 関連リソースが同じファイルに集約され、メンテナンス性が向上
- ファイル数が半減し、全体構成が把握しやすくなった
- レイヤーごとの責務が明確化された
