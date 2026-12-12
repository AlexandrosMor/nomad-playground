job "payment-service" {
  datacenters = ["dc1"]
  type        = "service"

  group "api" {
    count = 3

    network {
      port "http" {
        to = 8080
      }
    }

    task "payment-api" {
      driver = "docker"

      config {
        image      = "payment-service:1.0.0"
        ports      = ["http"]
        force_pull = false
      }

      env {
        SERVER_PORT            = "8080"
        APP_VERSION            = "1.0.0"
        SPRING_PROFILES_ACTIVE = "lab"
        INSTANCE_ID            = "${NOMAD_ALLOC_ID}"
      }

      resources {
        cpu    = 500
        memory = 512
      }
    }
  }
}
