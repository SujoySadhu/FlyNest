// FlyNest CI (ADR-0019, ADR-0011): build, scan and push every changed service image to ECR.
// The job itself is defined in infra/jenkins/jenkins.yaml; it checks GitHub every 2 minutes.
// One stage per step, so the Stage View shows exactly which step failed.
pipeline {
  agent any

  options {
    disableConcurrentBuilds()
    timestamps()
    buildDiscarder(logRotator(numToKeepStr: '20'))
  }

  parameters {
    // For a manual run: rebuild and rescan every service, not only the changed ones.
    booleanParam(name: 'BUILD_ALL', defaultValue: false, description: 'Build and scan every service')
  }

  stages {
    stage('Find changed services') {
      steps {
        script {
          // Services whose folder changed since the last successful build.
          // On the very first build, or when BUILD_ALL is ticked, every service is built.
          def list = sh(returnStdout: true, script: '''
            if [ "$BUILD_ALL" != "true" ] && [ -n "$GIT_PREVIOUS_SUCCESSFUL_COMMIT" ]; then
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

    stage('Build') {
      when { expression { env.SERVICES?.trim() } }
      steps {
        sh 'for service in $SERVICES; do bash scripts/ci-build-push.sh build "$service"; done'
      }
    }

    stage('Scan') {
      when { expression { env.SERVICES?.trim() } }
      steps {
        sh 'for service in $SERVICES; do bash scripts/ci-build-push.sh scan "$service"; done'
      }
    }

    stage('Push to ECR') {
      when { expression { env.SERVICES?.trim() } }
      steps {
        withCredentials([usernamePassword(credentialsId: 'aws-ci',
                                          usernameVariable: 'AWS_ACCESS_KEY_ID',
                                          passwordVariable: 'AWS_SECRET_ACCESS_KEY')]) {
          sh '''
            # Keep the ECR login only for this stage: a private Docker config folder, deleted at the end.
            export DOCKER_CONFIG="$(mktemp -d)"
            trap 'rm -rf "$DOCKER_CONFIG"' EXIT
            ACCOUNT="$(aws sts get-caller-identity --query Account --output text)"
            aws ecr get-login-password --region us-east-1 \
              | docker login --username AWS --password-stdin "${ACCOUNT}.dkr.ecr.us-east-1.amazonaws.com"
            for service in $SERVICES; do
              bash scripts/ci-build-push.sh push "$service"
            done
          '''
        }
      }
    }
  }
}
