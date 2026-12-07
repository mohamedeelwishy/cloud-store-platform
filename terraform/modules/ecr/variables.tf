variable "name_prefix" {
  description = "Prefix for ECR repository names."
  type        = string
}

variable "repositories" {
  description = "List of microservice names to create ECR repositories for."
  type        = list(string)
}

