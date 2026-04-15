variable "aws_region" {
  description = "AWS region for resources"
  type        = string
}

variable "openai_api_key" {
  description = "OpenAI API key for the researcher agent"
  type        = string
  sensitive   = true
}

variable "alex_api_endpoint" {
  description = "Alex API endpoint from Part 3"
  type        = string
}

variable "alex_api_key" {
  description = "Alex API key from Part 3"
  type        = string
  sensitive   = true
}

variable "scheduler_enabled" {
  description = "Enable automated research scheduler"
  type        = bool
  default     = false
}

# ========================================
# Auto-scaling — tuned for long-running agent calls
# ========================================
# Each /research call takes 80-110s and App Runner's routing layer caps at
# ~120s. With multiple concurrent requests queued on a single instance, the
# second+ request waits behind the first and 504s. Setting max_concurrency
# = 1 forces App Runner to spin up a NEW instance for each concurrent
# request, so every request gets its own CPU/memory and finishes inside the
# 120s window.

variable "apprunner_max_concurrency" {
  description = "Max concurrent requests per App Runner instance before a new one spins up. Set to 1 for long-running agent workloads."
  type        = number
  default     = 1
}

variable "apprunner_min_size" {
  description = "Minimum number of App Runner instances kept warm. AWS requires >= 1. App Runner hibernates idle instances automatically (charges only provisioned memory when idle), so leaving this at 1 is nearly free. For zero cost when idle, pause the service or terraform destroy."
  type        = number
  default     = 1

  validation {
    condition     = var.apprunner_min_size >= 1
    error_message = "apprunner_min_size must be >= 1. App Runner does not support scale-to-zero via min_size; pause the service or terraform destroy for zero-cost idle."
  }
}

variable "apprunner_max_size" {
  description = "Maximum number of App Runner instances (caps horizontal scaling)"
  type        = number
  default     = 5
}