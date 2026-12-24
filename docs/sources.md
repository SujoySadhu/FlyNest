# FlyNest Sources and Third-Party Components

| Field | Value |
| --- | --- |
| Version | 1.0 |
| Date | 24 December 2026 |
| Owner | Sujoy (trainee 30259) |
| Ticket | [T4.4.3 #660067](https://redmine.bjitgroup.com/issues/660067) |

This document lists the third-party components that FlyNest uses, and the official documentation on which its configuration is based.

## 1. Origin of the code

| Part | Origin |
| --- | --- |
| Application ([apps/](../apps/)) | Written for this project. No existing application was reused ([ADR-0001](adr/0001-own-application.md)) |
| Infrastructure, pipelines, deployment, scripts, data pipeline, documents | Written for this project |

No code was copied from other repositories or public examples. Third-party software is used unchanged, as a package, chart or image.

## 2. Container images

| Image | Purpose |
| --- | --- |
| [node](https://hub.docker.com/_/node), [python](https://hub.docker.com/_/python), [golang](https://hub.docker.com/_/golang), [distroless](https://github.com/GoogleContainerTools/distroless), [nginx-unprivileged](https://hub.docker.com/r/nginxinc/nginx-unprivileged) | Base images of the services |
| [postgres](https://hub.docker.com/_/postgres), [redis](https://hub.docker.com/_/redis), [rabbitmq](https://hub.docker.com/_/rabbitmq), [mailpit](https://hub.docker.com/r/axllent/mailpit) | Data stores, messages, test inbox |
| [migrate](https://hub.docker.com/r/migrate/migrate), [aws-cli](https://hub.docker.com/r/amazon/aws-cli) | Database migrations; upload of exports and backups |
| [jenkins](https://hub.docker.com/r/jenkins/jenkins), [grafana](https://hub.docker.com/r/grafana/grafana) | Tools on the ops VM |

The versions are defined in the Dockerfiles, in [deploy/base](../deploy/base/) and in [ops-compose.yml](../infra/vagrant/ops-compose.yml).

## 3. Helm charts and installers

| Component | Source |
| --- | --- |
| kube-prometheus-stack | [prometheus-community/helm-charts](https://github.com/prometheus-community/helm-charts) |
| Argo Rollouts | [argoproj/argo-helm](https://github.com/argoproj/argo-helm) |
| KEDA | [kedacore/charts](https://github.com/kedacore/charts) |
| Fluent Bit | [fluent/helm-charts](https://github.com/fluent/helm-charts) |
| Argo CD Core | [argoproj/argo-cd](https://github.com/argoproj/argo-cd), official installation file |
| k3s | [get.k3s.io](https://get.k3s.io), official installation script |
| ECR credential provider | [kubernetes/cloud-provider-aws](https://github.com/kubernetes/cloud-provider-aws) |
| Trivy, Gitleaks, Syft, Cosign, Kustomize, kubectl, AWS CLI | Official releases, listed in the [Jenkins Dockerfile](../infra/jenkins/Dockerfile) |

The chart versions are in [deploy/argocd](../deploy/argocd/).

## 4. Libraries

| Language | List with versions |
| --- | --- |
| JavaScript, TypeScript | `package-lock.json` of [auth-service](../apps/auth-service/package-lock.json), [payment-service](../apps/payment-service/package-lock.json) and [web](../apps/web/package-lock.json) |
| Python | `requirements.txt` of [flight-service](../apps/flight-service/requirements.txt), [notification-service](../apps/notification-service/requirements.txt) and [data-generator](../apps/data-generator/requirements.txt) |
| Go | [go.mod](../apps/booking-service/go.mod) of booking-service |

Jenkins also stores a complete list of the packages in each image (SBOM) with every build.

## 5. Documentation used

| Subject | Source |
| --- | --- |
| Kubernetes | [kubernetes.io/docs](https://kubernetes.io/docs/), [docs.k3s.io](https://docs.k3s.io/) |
| Terraform, AWS provider | [developer.hashicorp.com/terraform](https://developer.hashicorp.com/terraform/docs), [registry.terraform.io](https://registry.terraform.io/providers/hashicorp/aws/latest/docs) |
| AWS | [docs.aws.amazon.com](https://docs.aws.amazon.com/) |
| Argo CD, Argo Rollouts | [argo-cd.readthedocs.io](https://argo-cd.readthedocs.io/), [argo-rollouts.readthedocs.io](https://argo-rollouts.readthedocs.io/) |
| Prometheus, Grafana | [prometheus.io/docs](https://prometheus.io/docs/), [grafana.com/docs](https://grafana.com/docs/) |
| Error-budget alerts | [Site Reliability Workbook, chapter 5](https://sre.google/workbook/alerting-on-slos/) |
| Jenkins, Vagrant | [jenkins.io/doc](https://www.jenkins.io/doc/), [developer.hashicorp.com/vagrant](https://developer.hashicorp.com/vagrant/docs) |
| Trivy, Cosign | [trivy.dev](https://trivy.dev/), [docs.sigstore.dev](https://docs.sigstore.dev/) |
| Databricks | [docs.databricks.com](https://docs.databricks.com/) |
