# KEDA: escala os consumidores pela profundidade das filas SQS (ADR-H-05). A credencial da
# AWS vem do no (LabRole pelo IMDS, hop limit 2 no launch template); ver QF3-03 e poc/keda.
# Chart fixado na versao estavel mais recente em 2026-12-06 (2.21.1).
resource "helm_release" "keda" {
  name             = "keda"
  repository       = "https://kedacore.github.io/charts"
  chart            = "keda"
  version          = "2.21.1"
  namespace        = "keda"
  create_namespace = true

  atomic          = true
  cleanup_on_fail = true
  wait            = true
  timeout         = 300

  # Requests minimos: o cluster tem 3 nodes t3.medium e o KEDA nao precisa de mais.
  values = [
    yamlencode({
      resources = {
        operator = {
          requests = { cpu = "50m", memory = "128Mi" }
          limits   = { memory = "256Mi" }
        }
        metricServer = {
          requests = { cpu = "50m", memory = "64Mi" }
          limits   = { memory = "128Mi" }
        }
        webhooks = {
          requests = { cpu = "20m", memory = "32Mi" }
          limits   = { memory = "64Mi" }
        }
      }
    })
  ]

  depends_on = [aws_eks_node_group.this, aws_eks_addon.metrics_server]
}
