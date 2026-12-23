// FlyNest CI/CD (ADR-0019, ADR-0011, ADR-0012, ADR-0013, ADR-0006).
// Every changed service passes the same gates, in this order. A failed gate stops the build,
// so no image reaches ECR if a test fails, a secret leaks or a Critical flaw is found.
//   1. Secret scan    Gitleaks on the new commits
//   2. Lint and test  each changed service, in its own language image; JUnit reports published
//   3. Build          the image (--no-cache)
//   4. Image scan     Trivy: any Critical vulnerability or any secret stops the build; High is recorded
//   5. SBOM           Syft: the list of everything inside each image, kept with the build
//   6. Push and sign  main only: push to ECR, sign the digest with Cosign, check the signature
// Then, on main only, the release to DEV (T3.1.2):
//   7. Update DEV     record the new digests in deploy/overlays/dev and push that commit to main
//   8. Wait for DEV   Argo CD deploys it by itself; Jenkins only watches, with read-only access
//   9. Smoke test DEV the end-to-end journey against DEV
// The job itself is defined in infra/jenkins/jenkins.yaml. It checks GitHub every 2 minutes.
// PROD is never released from here: Jenkinsfile.promote (job flynest-promote-prod) does that,
// after my approval (T3.1.3).
// One stage per step, so the Stage View shows exactly which step stopped a build.

// Only main produces release images and DEV releases. Other branches (used to prove each gate)
// stop before the push.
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
    // The same two parameters are declared on both jobs in infra/jenkins/jenkins.yaml.
    // BRANCH is used only by flynest-branch-check; flynest-build always builds main.
    string(name: 'BRANCH', defaultValue: 'main', description: 'Used only by flynest-branch-check. flynest-build always builds main.')
    booleanParam(name: 'BUILD_ALL', defaultValue: false, description: 'Build and scan every service')
  }

  stages {
    stage('Find changed services') {
      steps {
        // Reports of this build only: test results, scan results, SBOMs and image digests.
        sh 'rm -rf reports && mkdir reports'
        script {
          // The commits this build is about:
          //   main:          everything since the last successful build of main;
          //   other branch:  everything on the branch that is not on main yet.
          // A branch is compared with main because Jenkins remembers the last successful
          // commit per branch, and a new branch has none.
          if (onMain()) {
            env.BASE = env.GIT_PREVIOUS_SUCCESSFUL_COMMIT ?: ''
          } else {
            env.BASE = 'origin/main'
          }
          // Services whose folder changed in those commits.
          // With no base (the very first build), or when BUILD_ALL is ticked, every service is built.
          def list = sh(returnStdout: true, script: '''
            if [ "$BUILD_ALL" != "true" ] && [ -n "$BASE" ]; then
              git diff --name-only "$BASE" HEAD -- apps/ | cut -d/ -f2 | sort -u
            else
              ls apps
            fi | while read -r service; do
              if [ -f "apps/$service/Dockerfile" ]; then echo "$service"; fi
            done
          ''').trim()
          env.SERVICES = list.replace('\n', ' ')
          echo "Branch: ${env.GIT_BRANCH}. Compared with: ${env.BASE ?: 'nothing (first build)'}. Services to build: ${env.SERVICES ?: 'none'}"
        }
      }
    }

    stage('Secret scan (Gitleaks)') {
      steps {
        // Scans every commit from the base above to this one (ADR-0012).
        // With no base (the very first build) only the latest commit: the whole history was
        // scanned by hand on 10 Dec (ADR-0008). Reviewed exceptions are in .gitleaks.toml.
        // --redact hides the value; --no-color keeps the Jenkins log readable.
        sh '''
          if [ -n "$BASE" ]; then
            RANGE="$BASE..HEAD"
          else
            RANGE="-1"
          fi
          echo "=== Scanning the commits: $RANGE"
          gitleaks git --log-opts="$RANGE" --redact --no-color --verbose \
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
            # AWS refuses a wrong clock, for example after the laptop has slept.
            bash scripts/ci-wait-clock.sh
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

    stage('Update DEV (Git)') {
      when { expression { env.SERVICES?.trim() && onMain() } }
      steps {
        // The only write Jenkins makes for a release: one commit to the DEV overlay in Git,
        // with a deploy key that can push to this repository only (ADR-0006).
        withCredentials([sshUserPrivateKey(credentialsId: 'github-push-key', keyFileVariable: 'PUSH_KEY')]) {
          sh 'bash scripts/ci-deploy-dev.sh update'
        }
      }
    }

    stage('Wait for DEV (Argo CD)') {
      when { expression { env.SERVICES?.trim() && onMain() } }
      steps {
        sh 'bash scripts/ci-deploy-dev.sh wait'
      }
    }

    stage('Smoke test DEV') {
      when { expression { env.SERVICES?.trim() && onMain() } }
      steps {
        sh 'bash scripts/ci-deploy-dev.sh smoke'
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
