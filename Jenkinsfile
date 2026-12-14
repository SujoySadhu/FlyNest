// FlyNest CI (ADR-0019, ADR-0011, ADR-0012, ADR-0013).
// Every changed service passes the same gates, in this order. A failed gate stops the build,
// so no image reaches ECR if a test fails, a secret leaks or a Critical flaw is found.
//   1. Secret scan    Gitleaks on the new commits
//   2. Lint and test  each changed service, in its own language image; JUnit reports published
//   3. Build          the image (--no-cache)
//   4. Image scan     Trivy: any Critical vulnerability or any secret stops the build; High is recorded
//   5. SBOM           Syft: the list of everything inside each image, kept with the build
//   6. Push and sign  main only: push to ECR, sign the digest with Cosign, check the signature
// The job itself is defined in infra/jenkins/jenkins.yaml. It checks GitHub every 2 minutes.
// One stage per step, so the Stage View shows exactly which gate stopped a build.

// Only main produces release images. Other branches (used to prove each gate) stop before the push.
def onMain() {
  return env.GIT_BRANCH == 'origin/main' || env.GIT_BRANCH == 'main'
}

pipeline {
  agent any

  options {
    disableConcurrentBuilds()
    timestamps()
    buildDiscarder(logRotator(numToKeepStr: '20'))
  }

  parameters {
    // The same two parameters are declared on the job in infra/jenkins/jenkins.yaml.
    string(name: 'BRANCH', defaultValue: 'main', description: 'Branch to build. Only main is pushed to ECR.')
    booleanParam(name: 'BUILD_ALL', defaultValue: false, description: 'Build and scan every service')
  }

  stages {
    stage('Find changed services') {
      steps {
        // Reports of this build only: test results, scan results, SBOMs and image digests.
        sh 'rm -rf reports && mkdir reports'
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
          echo "Branch: ${env.GIT_BRANCH}. Services to build: ${env.SERVICES ?: 'none'}"
        }
      }
    }

    stage('Secret scan (Gitleaks)') {
      steps {
        // Scans every commit that is new since the last successful build (ADR-0012).
        // On the very first build only the latest commit: the whole history was scanned by hand
        // on 10 Dec (ADR-0008). Reviewed exceptions are in .gitleaks.toml. --redact hides the value.
        sh '''
          if [ -n "$GIT_PREVIOUS_SUCCESSFUL_COMMIT" ]; then
            RANGE="$GIT_PREVIOUS_SUCCESSFUL_COMMIT..HEAD"
          else
            RANGE="-1"
          fi
          echo "=== Scanning the commits: $RANGE"
          gitleaks git --log-opts="$RANGE" --redact --verbose \
            --report-format json --report-path reports/gitleaks.json .
        '''
      }
    }

    stage('Lint and unit tests') {
      when { expression { env.SERVICES?.trim() } }
      steps {
        sh 'for service in $SERVICES; do bash scripts/ci-test.sh "$service"; done'
      }
      post {
        // Published even when a test fails, so the failing test is shown in Jenkins.
        always {
          junit allowEmptyResults: true, testResults: 'reports/*-junit.xml'
        }
      }
    }

    stage('Build') {
      when { expression { env.SERVICES?.trim() } }
      steps {
        sh 'for service in $SERVICES; do bash scripts/ci-build-push.sh build "$service"; done'
      }
    }

    stage('Image scan (Trivy)') {
      when { expression { env.SERVICES?.trim() } }
      steps {
        sh 'for service in $SERVICES; do bash scripts/ci-build-push.sh scan "$service"; done'
      }
    }

    stage('SBOM (Syft)') {
      when { expression { env.SERVICES?.trim() } }
      steps {
        sh 'for service in $SERVICES; do bash scripts/ci-build-push.sh sbom "$service"; done'
      }
    }

    stage('Push and sign') {
      when { expression { env.SERVICES?.trim() && onMain() } }
      steps {
        withCredentials([usernamePassword(credentialsId: 'aws-ci',
                                          usernameVariable: 'AWS_ACCESS_KEY_ID',
                                          passwordVariable: 'AWS_SECRET_ACCESS_KEY'),
                         file(credentialsId: 'cosign-key', variable: 'COSIGN_KEY_FILE'),
                         string(credentialsId: 'cosign-password', variable: 'COSIGN_PASSWORD')]) {
          sh '''
            # Keep the ECR login only for this stage: a private Docker config folder, deleted at the end.
            # Cosign reads the same login to store the signature next to the image.
            export DOCKER_CONFIG="$(mktemp -d)"
            trap 'rm -rf "$DOCKER_CONFIG"' EXIT
            ACCOUNT="$(aws sts get-caller-identity --query Account --output text)"
            aws ecr get-login-password --region us-east-1 \
              | docker login --username AWS --password-stdin "${ACCOUNT}.dkr.ecr.us-east-1.amazonaws.com"
            for service in $SERVICES; do
              bash scripts/ci-build-push.sh push "$service"
              bash scripts/ci-build-push.sh sign "$service"
            done
          '''
        }
      }
    }
  }

  post {
    // Kept with every build, green or red: Gitleaks and Trivy reports, SBOMs, image digests.
    always {
      archiveArtifacts artifacts: 'reports/**', allowEmptyArchive: true
    }
  }
}
