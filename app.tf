resource "kubernetes_namespace" "app" {
  metadata {
    name = "hiive-demo"
    labels = {
      name = "hiive-demo"
    }
  }

  depends_on = [module.eks]
}

resource "kubernetes_deployment" "hello" {
  metadata {
    name      = "hello"
    namespace = kubernetes_namespace.app.metadata[0].name
    labels = {
      app = "hello"
    }
  }

  spec {
    replicas = 2

    selector {
      match_labels = {
        app = "hello"
      }
    }

    template {
      metadata {
        labels = {
          app = "hello"
        }
      }

      spec {
        container {
          name  = "hello"
          image = local.app_image

          port {
            name           = "http"
            container_port = 80
          }

          resources {
            requests = {
              cpu    = "50m"
              memory = "64Mi"
            }
            limits = {
              cpu    = "250m"
              memory = "256Mi"
            }
          }

          readiness_probe {
            http_get {
              path = "/"
              port = "http"
            }
            initial_delay_seconds = 5
            period_seconds        = 10
          }

          liveness_probe {
            http_get {
              path = "/"
              port = "http"
            }
            initial_delay_seconds = 15
            period_seconds        = 20
          }
        }
      }
    }
  }

  depends_on = [module.eks]
}

resource "kubernetes_service" "hello" {
  metadata {
    name      = "hello"
    namespace = kubernetes_namespace.app.metadata[0].name
    labels = {
      app = "hello"
    }
  }

  spec {
    type = "ClusterIP"

    selector = {
      app = "hello"
    }

    port {
      name        = "http"
      port        = 80
      target_port = "http"
    }
  }
}
