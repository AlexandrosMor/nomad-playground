job "payment-service" {
  datacenters = ["dc1"]
  type        = "service"

  group "api" {
    count = 3

    update {
      canary            = 1
      auto_promote      = false
      auto_revert       = true
      max_parallel      = 1
      health_check      = "task_states"
      min_healthy_time  = "15s"
      healthy_deadline  = "2m"
      progress_deadline = "1h"
    }

    service {
      name     = "payment-service"
      provider = "nomad"
      port     = "http"

      check {
        name     = "readiness"
        type     = "http"
        path     = "/actuator/health/readiness"
        interval = "5s"
        timeout  = "2s"
      }
    }

    network {
      port "http" {
        to = 8080
      }
    }

    task "payment-api" {
      driver = "docker"

      config {
        image      = "payment-service:3.0.0"
        ports      = ["http"]
        force_pull = false
      }

      env {
        SERVER_PORT            = "8080"
        APP_VERSION            = "3.0.0"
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
