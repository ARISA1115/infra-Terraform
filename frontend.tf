# フロントエンド配信関連リソースの定義
# S3 バケット、CloudFront、Route53 を集約

# ============================================================================
# S3 バケット（フロントエンド）
# ============================================================================

# S3 バケットの定義（CloudFront 経由でアクセスするためのバケット）
resource "aws_s3_bucket" "frontend_bucket" {
  bucket = var.s3_bucket_name

  tags = {
    Name        = "${var.project_prefix}-saburo-frontend"
    Environment = "Production"
  }
}

# 所有権制御の設定(ACLを無効化)
resource "aws_s3_bucket_ownership_controls" "frontend" {
  bucket = aws_s3_bucket.frontend_bucket.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

# パブリックアクセスブロックの設定
resource "aws_s3_bucket_public_access_block" "frontend" {
  bucket = aws_s3_bucket.frontend_bucket.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# バケットポリシー（OAC のみアクセス許可）
resource "aws_s3_bucket_policy" "frontend_bucket_policy" {
  bucket = aws_s3_bucket.frontend_bucket.id

  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Sid = "AllowCloudFrontServicePrincipal",
        Effect = "Allow",
        Principal = {
          Service = "cloudfront.amazonaws.com"
        },
        Action = "s3:GetObject",
        Resource = "${aws_s3_bucket.frontend_bucket.arn}/*"
        Condition = {
          StringEquals = {
            "AWS:SourceArn" = aws_cloudfront_distribution.saburo_distribution.arn
          }
        }      
      }
    ]
  })
}

# CORS設定（フロントエンド用）
resource "aws_s3_bucket_cors_configuration" "frontend_bucket_cors" {
  bucket = aws_s3_bucket.frontend_bucket.id

  cors_rule {
    allowed_headers = ["*"]
    allowed_methods = ["GET", "HEAD"]
    allowed_origins = ["https://saburo.xyz", "https://*.cloudfront.net"]
    expose_headers  = ["ETag"]
    max_age_seconds = 3000
  }
}

# 静的ウェブサイトホスティング設定（フロントエンド用）- SPA対応
resource "aws_s3_bucket_website_configuration" "frontend_bucket_website" {
  bucket = aws_s3_bucket.frontend_bucket.id

  index_document {
    suffix = "index.html"
  }

  error_document {
    key = "index.html"
  }
}

# ============================================================================
# S3 バケット（メンテナンス）
# ============================================================================

# メンテナンス用 S3 バケットの定義
resource "aws_s3_bucket" "maintenance_bucket" {
  bucket = var.maintenance_bucket_name

  tags = {
    Name        = "${var.project_prefix}-saburo-maintenance"
    Environment = "Production"
  }
}

# S3 バケットの静的ウェブサイトホスティング構成
resource "aws_s3_bucket_website_configuration" "maintenance" {
  bucket = aws_s3_bucket.maintenance_bucket.id

  index_document {
    suffix = "503.html"
  }

  error_document {
    key = "503.html"
  }
}

# 所有権制御の設定(ACLを無効化)
resource "aws_s3_bucket_ownership_controls" "maintenance" {
  bucket = aws_s3_bucket.maintenance_bucket.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

# パブリックアクセスブロックの設定
resource "aws_s3_bucket_public_access_block" "maintenance" {
  bucket = aws_s3_bucket.maintenance_bucket.id

  block_public_acls       = false
  block_public_policy     = false
  ignore_public_acls      = false
  restrict_public_buckets = false
}

# バケットポリシー(Route53 → S3)
resource "aws_s3_bucket_policy" "maintenance_bucket_policy" {
  bucket = aws_s3_bucket.maintenance_bucket.id

  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Sid = "AllowPublicReadForStaticSite",
        Effect = "Allow",
        Principal = "*",
        Action = "s3:GetObject",
        Resource = "${aws_s3_bucket.maintenance_bucket.arn}/*"   
      }
    ]
  })

  depends_on = [
    aws_s3_bucket_public_access_block.maintenance
  ]
}

# ============================================================================
# CloudFront
# ============================================================================

# CloudFront OAC の定義（S3とセキュア連携するため）
resource "aws_cloudfront_origin_access_control" "frontend_oac" {
  name                              = "${var.project_prefix}-frontend-oac"
  description                       = "OAC for saburo-frontend S3 bucket access"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

resource "aws_cloudfront_origin_access_control" "maintenance_oac" {
  name                              = "${var.project_prefix}-maintenance-oac"
  description                       = "OAC for saburo-maintenance S3 bucket access"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

# SPA専用キャッシュポリシー（HTMLページ用）
resource "aws_cloudfront_cache_policy" "spa_cache_policy" {
  name        = "${var.project_prefix}-spa-cache-policy"
  comment     = "Cache policy for SPA HTML pages - no cache for dynamic routing"
  default_ttl = 0
  max_ttl     = 86400
  min_ttl     = 0

  parameters_in_cache_key_and_forwarded_to_origin {
    enable_accept_encoding_brotli = true
    enable_accept_encoding_gzip   = true

    query_strings_config {
      query_string_behavior = "none"
    }

    headers_config {
      header_behavior = "none"
    }

    cookies_config {
      cookie_behavior = "none"
    }
  }
}

# 静的アセット用キャッシュポリシー（JS/CSS/画像用）
resource "aws_cloudfront_cache_policy" "static_assets_cache_policy" {
  name        = "${var.project_prefix}-static-assets-cache-policy"
  comment     = "Cache policy for static assets - long cache"
  default_ttl = 31536000
  max_ttl     = 31536000
  min_ttl     = 31536000

  parameters_in_cache_key_and_forwarded_to_origin {
    enable_accept_encoding_brotli = true
    enable_accept_encoding_gzip   = true

    query_strings_config {
      query_string_behavior = "none"
    }

    headers_config {
      header_behavior = "none"
    }

    cookies_config {
      cookie_behavior = "none"
    }
  }
}

# CloudFront ディストリビューション
resource "aws_cloudfront_distribution" "saburo_distribution" {
  enabled             = true
  is_ipv6_enabled     = true
  comment             = "CloudFront distribution for saburo.xyz"
  default_root_object = "index.html"

  aliases = ["saburo.xyz"]

  origin {
    domain_name              = aws_s3_bucket.frontend_bucket.bucket_regional_domain_name
    origin_id                = "${var.project_prefix}-saburo-frontend-origin"
    origin_access_control_id = aws_cloudfront_origin_access_control.frontend_oac.id
  }

  origin {
    domain_name              = aws_s3_bucket.maintenance_bucket.bucket_regional_domain_name
    origin_id                = "${var.project_prefix}-saburo-maintenance-origin"
    origin_access_control_id = aws_cloudfront_origin_access_control.maintenance_oac.id
  }

  # Next.jsの静的アセット用（JS/CSS）
  ordered_cache_behavior {
    path_pattern           = "/_next/static/*"
    target_origin_id       = "${var.project_prefix}-saburo-frontend-origin"
    allowed_methods        = ["GET", "HEAD", "OPTIONS"]
    cached_methods         = ["GET", "HEAD", "OPTIONS"]
    viewer_protocol_policy = "redirect-to-https"
    compress               = true

    cache_policy_id          = aws_cloudfront_cache_policy.static_assets_cache_policy.id
    origin_request_policy_id = data.aws_cloudfront_origin_request_policy.cors_custom_origin.id
  }

  # 画像ファイル用
  ordered_cache_behavior {
    path_pattern           = "/images/*"
    target_origin_id       = "${var.project_prefix}-saburo-frontend-origin"
    allowed_methods        = ["GET", "HEAD", "OPTIONS"]
    cached_methods         = ["GET", "HEAD", "OPTIONS"]
    viewer_protocol_policy = "redirect-to-https"
    compress               = true

    cache_policy_id          = aws_cloudfront_cache_policy.static_assets_cache_policy.id
    origin_request_policy_id = data.aws_cloudfront_origin_request_policy.cors_custom_origin.id
  }

  # 音声ファイル用
  ordered_cache_behavior {
    path_pattern           = "/sounds/*"
    target_origin_id       = "${var.project_prefix}-saburo-frontend-origin"
    allowed_methods        = ["GET", "HEAD", "OPTIONS"]
    cached_methods         = ["GET", "HEAD", "OPTIONS"]
    viewer_protocol_policy = "redirect-to-https"
    compress               = true

    cache_policy_id          = aws_cloudfront_cache_policy.static_assets_cache_policy.id
    origin_request_policy_id = data.aws_cloudfront_origin_request_policy.cors_custom_origin.id
  }

  # アイコンファビコン用
  ordered_cache_behavior {
    path_pattern           = "/favicon.ico"
    target_origin_id       = "${var.project_prefix}-saburo-frontend-origin"
    allowed_methods        = ["GET", "HEAD", "OPTIONS"]
    cached_methods         = ["GET", "HEAD", "OPTIONS"]
    viewer_protocol_policy = "redirect-to-https"
    compress               = true

    cache_policy_id          = aws_cloudfront_cache_policy.static_assets_cache_policy.id
    origin_request_policy_id = data.aws_cloudfront_origin_request_policy.cors_custom_origin.id
  }

  # デフォルト（すべてのHTMLページ・SPAルート）
  default_cache_behavior {
    target_origin_id       = "${var.project_prefix}-saburo-frontend-origin"
    allowed_methods        = ["GET", "HEAD", "OPTIONS"]
    cached_methods         = ["GET", "HEAD", "OPTIONS"]
    viewer_protocol_policy = "redirect-to-https"
    compress               = true

    cache_policy_id          = aws_cloudfront_cache_policy.spa_cache_policy.id
    origin_request_policy_id = data.aws_cloudfront_origin_request_policy.cors_custom_origin.id
  }

  # SPAルート対応（すべての4xxエラーを index.html へリダイレクト）
  custom_error_response {
    error_code            = 400
    response_code         = 200
    response_page_path    = "/index.html"
    error_caching_min_ttl = 0
  }

  custom_error_response {
    error_code            = 403
    response_code         = 200
    response_page_path    = "/index.html"
    error_caching_min_ttl = 0
  }

  custom_error_response {
    error_code            = 404
    response_code         = 200
    response_page_path    = "/index.html"
    error_caching_min_ttl = 0
  }

  custom_error_response {
    error_code            = 405
    response_code         = 200
    response_page_path    = "/index.html"
    error_caching_min_ttl = 0
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  price_class = "PriceClass_100"

  viewer_certificate {
    acm_certificate_arn      = var.acm_certificate_arn_us_east_1
    ssl_support_method       = "sni-only"
    minimum_protocol_version = "TLSv1.2_2021"
  }

  tags = {
    Name        = "${var.project_prefix}-saburo-cloudfront"
    Environment = "Production"
  }
}

# キャッシュポリシー（CloudFrontマネージド）
data "aws_cloudfront_cache_policy" "caching_optimized" {
  name = "Managed-CachingOptimized"
}

# オリジンリクエストポリシー（CloudFrontマネージド）
data "aws_cloudfront_origin_request_policy" "cors_custom_origin" {
  name = "Managed-CORS-CustomOrigin"
}

# ============================================================================
# Route53
# ============================================================================

# ホストゾーンを取得
data "aws_route53_zone" "saburo" {
  name = "saburo.xyz"
}

# Route 53 に CloudFront の Aレコードを追加(Primary)
resource "aws_route53_record" "saburo_cloudfront_primary" {
  zone_id        = data.aws_route53_zone.saburo.zone_id
  name           = "saburo.xyz"
  type           = "A"
  set_identifier = "cloudfront-primary"

  alias {
    name                   = aws_cloudfront_distribution.saburo_distribution.domain_name
    zone_id                = aws_cloudfront_distribution.saburo_distribution.hosted_zone_id
    evaluate_target_health = true
  }

  failover_routing_policy {
    type = "PRIMARY"
  }
}

# API サブドメイン用の Route53 レコード
resource "aws_route53_record" "api_subdomain" {
  zone_id = data.aws_route53_zone.saburo.zone_id
  name    = "api.saburo.xyz"
  type    = "A"

  alias {
    name                   = aws_lb.main_alb.dns_name
    zone_id                = aws_lb.main_alb.zone_id
    evaluate_target_health = true
  }
}

