// FlyNest CI (ADR-0019, ADR-0011): build, scan and push every changed service image to ECR.
// The job itself is defined in infra/jenkins/jenkins.yaml; it checks GitHub every 2 minutes.
pipeline {
  agent any

  options {
    disableConcurrentBuilds()
    timestamps()
    buildDiscarder(logRotator(numToKeepStr: '20'))
  }

  stages {
    stage('Find changed services') {
      steps {
        script {
          // Services whose folder changed since the last successful build.
          // On the very first build there is no earlier build, so every service is built.
          def list = sh(returnStdout: true, script: '''
            if [ -n "$GIT_PREVIOUS_SUCCESSFUL_COMMIT" ]; then
              git diff --name-only "$GIT_PREVIOUS_SUCCESSFUL_COMMIT" HEAD -- apps/ | cut -d/ -f2 | sort -u
            else
              ls apps
            fi | while read -r service; do
              if [ -f "apps/$service/Dockerfile" ]; then echo "$service"; fi
            done
          ''').trim()
          env.SERVICES = list.replace('\n', ' ')
          echo "Services to build: ${env.SERVICES ?: 'none'}"
        }
      }
    }

    stage('Build, scan and push') {
      when { expression { env.SERVICES?.trim() } }
      steps {
        withCredentials([usernamePassword(credentialsId: 'aws-ci',
                                          usernameVariable: 'AWS_ACCESS_KEY_ID',
                                          passwordVariable: 'AWS_SECRET_ACCESS_KEY')]) {
          sh '''
            # Keep the ECR login only for this build: a private Docker config folder, deleted at the end.
            export DOCKER_CONFIG="$(mktemp -d)"
            trap 'rm -rf "$DOCKER_CONFIG"' EXIT
            ACCOUNT="$(aws sts get-caller-identity --query Account --output text)"
            aws ecr get-login-password --region us-east-1 \
              | docker login --username AWS --password-stdin "${ACCOUNT}.dkr.ecr.us-east-1.amazonaws.com"
            for service in $SERVICES; do
              bash scripts/ci-build-push.sh "$service"
            done
          '''
        }
      }
    }
  }
}
