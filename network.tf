# ネットワーク関連リソースの定義
# VPC、サブネット、ゲートウェイ、ルートテーブル、セキュリティグループ、VPCエンドポイントを集約

# ============================================================================
# VPC
# ============================================================================

# VPC の定義
# DNS サポートとホスト名付与を有効にした基本構成の VPC を作成
resource "aws_vpc" "main" {
  cidr_block           = "10.0.0.0/16"              # VPC の CIDR 範囲
  enable_dns_support   = true                       # DNS 解決を有効化
  enable_dns_hostnames = true                       # ホスト名の自動割り当てを有効化

  tags = {
    Name = "${var.project_prefix}-vpc"              # VPC に名前タグを付与
  }
}

# ============================================================================
# サブネット
# ============================================================================

# パブリックサブネット（AZ: ap-northeast-1a）
resource "aws_subnet" "public1" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.0.0/24"
  availability_zone = "ap-northeast-1a"

  tags = {
    Name = "${var.project_prefix}-subnet-public1-ap-northeast-1a"
  }
}

# パブリックサブネット（AZ: ap-northeast-1c）
resource "aws_subnet" "public2" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.1.0/24"
  availability_zone = "ap-northeast-1c"

  tags = {
    Name = "${var.project_prefix}-public2-ap-northeast-1c"
  }
}

# プライベートサブネット（AZ: ap-northeast-1a）
resource "aws_subnet" "private1" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.2.0/24"
  availability_zone = "ap-northeast-1a"

  tags = {
    Name = "${var.project_prefix}-subnet-private1-ap-northeast-1a"
  }
}

# プライベートサブネット（AZ: ap-northeast-1c）
resource "aws_subnet" "private2" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.3.0/24"
  availability_zone = "ap-northeast-1c"

  tags = {
    Name = "${var.project_prefix}-subnet-private2-ap-northeast-1c"
  }
}

# プライベートサブネット（AZ: ap-northeast-1a, 別のCIDRブロック）
resource "aws_subnet" "private3" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.4.0/24"
  availability_zone = "ap-northeast-1a"

  tags = {
    Name = "${var.project_prefix}-subnet-private3-ap-northeast-1a"
  }
}

# プライベートサブネット（AZ: ap-northeast-1c, 別のCIDRブロック）
resource "aws_subnet" "private4" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.5.0/24"
  availability_zone = "ap-northeast-1c"

  tags = {
    Name = "${var.project_prefix}-subnet-private4-ap-northeast-1c"
  }
}

# ============================================================================
# インターネットゲートウェイ
# ============================================================================

# インターネットゲートウェイ（IGW）の定義
# VPC に対してインターネットアクセスを提供するための構成
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id  # 接続対象の VPC を指定

  tags = {
    Name = "${var.project_prefix}-igw"  # 識別用のタグを設定
  }
}

# ============================================================================
# NAT ゲートウェイ
# ============================================================================

# NAT ゲートウェイ用の Elastic IP（EIP）の定義
resource "aws_eip" "nat" {
  domain = "vpc"                     # VPC 用の EIP を指定

  tags = {
    Name = "${var.project_prefix}-eip-ap-northeast-1a"
  }
}

# NAT ゲートウェイの定義（パブリックサブネットに配置）
resource "aws_nat_gateway" "public1" {
  allocation_id = aws_eip.nat.id               # 上記 EIP を割り当て
  subnet_id     = aws_subnet.public1.id        # NAT ゲートウェイを配置するパブリックサブネット

  tags = {
    Name = "${var.project_prefix}-nat-public1-ap-northeast-1a"
  }

  depends_on = [aws_internet_gateway.main]     # IGW が先に作成されるように依存関係を明示
}

# ============================================================================
# ルートテーブル
# ============================================================================

# パブリックルートテーブル
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "${var.project_prefix}-rtb-public"
  }
}

# パブリックルートテーブルにインターネットアクセスを許可するルートを追加
resource "aws_route" "public_internet_access" {
  route_table_id         = aws_route_table.public.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.main.id
}

# パブリックサブネットをルートテーブルに関連付け
resource "aws_route_table_association" "public1" {
  subnet_id      = aws_subnet.public1.id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table_association" "public2" {
  subnet_id      = aws_subnet.public2.id
  route_table_id = aws_route_table.public.id
}

# プライベートルートテーブル（AZ: ap-northeast-1a）
resource "aws_route_table" "private1" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "${var.project_prefix}-rtb-private1-ap-northeast-1a"
  }
}

# NAT ゲートウェイを経由したインターネットアクセスのルート
resource "aws_route" "private1_nat_access" {
  route_table_id         = aws_route_table.private1.id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.public1.id
}

resource "aws_route_table_association" "private1" {
  subnet_id      = aws_subnet.private1.id
  route_table_id = aws_route_table.private1.id
}

# プライベートルートテーブル（AZ: ap-northeast-1c）
resource "aws_route_table" "private2" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "${var.project_prefix}-rtb-private2-ap-northeast-1c"
  }
}

resource "aws_route" "private2_nat_access" {
  route_table_id         = aws_route_table.private2.id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.public1.id
}

resource "aws_route_table_association" "private2" {
  subnet_id      = aws_subnet.private2.id
  route_table_id = aws_route_table.private2.id
}

# プライベートルートテーブル（AZ: ap-northeast-1a, 別の CIDR）
resource "aws_route_table" "private3" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "${var.project_prefix}-rtb-private3-ap-northeast-1a"
  }
}

resource "aws_route" "private3_nat_access" {
  route_table_id         = aws_route_table.private3.id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.public1.id
}

resource "aws_route_table_association" "private3" {
  subnet_id      = aws_subnet.private3.id
  route_table_id = aws_route_table.private3.id
}

# プライベートルートテーブル（AZ: ap-northeast-1c, 別の CIDR）
resource "aws_route_table" "private4" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "${var.project_prefix}-rtb-private4-ap-northeast-1c"
  }
}

resource "aws_route" "private4_nat_access" {
  route_table_id         = aws_route_table.private4.id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.public1.id
}

resource "aws_route_table_association" "private4" {
  subnet_id      = aws_subnet.private4.id
  route_table_id = aws_route_table.private4.id
}

# ============================================================================
# セキュリティグループ
# ============================================================================

# パブリック（ALB）用セキュリティグループ（HTTPS トラフィックを許可）
resource "aws_security_group" "alb_sg" {
  vpc_id = aws_vpc.main.id

  # インバウンドルール: HTTP (80) の受信を全インターネットから許可
  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # インバウンドルール: HTTPS (443) の受信を全インターネットから許可
  ingress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # アウトバウンドルール: すべての通信を許可
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.project_prefix}-alb-sg"
  }
}

# ECS 用のセキュリティグループ（アプリケーションの通信を制御）
resource "aws_security_group" "ecs_sg" {
  vpc_id = aws_vpc.main.id

  # VPCエンドポイント（SSM経由のECS Exec）からのリクエストを許可（ポート443）
  ingress {
  from_port   = 443
  to_port     = 443
  protocol    = "tcp"
  cidr_blocks = ["10.0.0.0/16"] # VPC内通信を許可（VPCエンドポイント用）
}

  # ALB からのリクエストを許可（FastAPIのアプリ: ポート8000）
  ingress {
    from_port       = 8000
    to_port         = 8000
    protocol        = "tcp"
    security_groups = [aws_security_group.alb_sg.id]
  }

  # すべてのアウトバウンドトラフィックを許可
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.project_prefix}-ecs-sg"
  }
}

# RDS 用セキュリティグループ（データベースへのアクセスを制御）
resource "aws_security_group" "rds_sg" {
  vpc_id = aws_vpc.main.id

  # インバウンドルール: MySQL (3306) の接続を VPC 内のリソースから許可
  ingress {
    from_port   = 3306
    to_port     = 3306
    protocol    = "tcp"
    security_groups = [aws_security_group.ecs_sg.id]
  }

  # アウトバウンドルール: すべての通信を許可
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.project_prefix}-rds-sg"
  }
}

# ============================================================================
# VPC エンドポイント
# ============================================================================

# SSM エンドポイントの定義（Systems Manager から Fargate タスクへの接続を確立するために使用）
resource "aws_vpc_endpoint" "interface_ssm" {
    vpc_id              = aws_vpc.main.id
    service_name        = "com.amazonaws.ap-northeast-1.ssm"
    vpc_endpoint_type   = "Interface"
    subnet_ids          = [aws_subnet.private1.id, aws_subnet.private2.id]
    security_group_ids  = [aws_security_group.ecs_sg.id]
    private_dns_enabled = true

    tags = {
        Name = "${var.project_prefix}-vpc-endpoint-ssm"
    }
}

# SSM Messages エンドポイントの定義（Fargate タスクとSystems Manager間のメッセージングを提供）
resource "aws_vpc_endpoint" "interface_ssm_messages" {
    vpc_id              = aws_vpc.main.id
    service_name        = "com.amazonaws.ap-northeast-1.ssmmessages"
    vpc_endpoint_type   = "Interface"
    subnet_ids          = [aws_subnet.private1.id, aws_subnet.private2.id]
    security_group_ids  = [aws_security_group.ecs_sg.id]
    private_dns_enabled = true

    tags = {
      Name = "${var.project_prefix}-vpc-endpoint-ssm-messages"
    }
}

# EC2 Messages エンドポイントの定義（Fargate タスクとEC2間のメッセージングを提供）
resource "aws_vpc_endpoint" "interface_ec2_messages" {
    vpc_id              = aws_vpc.main.id
    service_name        = "com.amazonaws.ap-northeast-1.ec2messages"
    vpc_endpoint_type   = "Interface"
    subnet_ids          = [aws_subnet.private1.id, aws_subnet.private2.id]
    security_group_ids  = [aws_security_group.ecs_sg.id]
    private_dns_enabled = true

    tags = {
        Name = "${var.project_prefix}-vpc-endpoint-ec2-messages"
    }
}

