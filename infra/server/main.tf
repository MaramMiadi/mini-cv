terraform {
  required_providers {
    docker = {
      source  = "kreuzwerker/docker"
      version = "~> 3.6"
    }
  }
}
provider "docker" {
  host = "unix:///var/run/docker.sock"
}
resource "docker_image" "server" {
  name         = "nginx:stable-alpine"
  keep_locally = true
}
resource "docker_container" "server" {
  name  = "portfolio-act6-web"
  image = docker_image.server.image_id
  ports {
    ip       = "127.0.0.1"
    internal = 80
    external = 18086
  }
}
output "server_name" {
  value = docker_container.server.name
}
