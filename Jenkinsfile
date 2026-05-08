// Production Cassandra Multi-DC Cluster Deployment
// Jenkins Declarative Pipeline
// Requires: Ansible, SSH credentials, Vault (optional)

pipeline {
    agent any

    parameters {
        choice(
            name: 'ACTION',
            choices: ['deploy', 'rolling-restart', 'verify', 'upgrade', 'decommission-node'],
            description: 'Operation to perform'
        )
        string(
            name: 'INVENTORY',
            defaultValue: 'ansible/inventory/hosts.yml',
            description: 'Ansible inventory file path'
        )
        string(
            name: 'CASSANDRA_VERSION',
            defaultValue: '4.1.4',
            description: 'Apache Cassandra version to deploy'
        )
        string(
            name: 'TARGET_NODE',
            defaultValue: '',
            description: 'Target node for rolling-restart or decommission (leave empty for all)'
        )
        booleanParam(
            name: 'SKIP_PREFLIGHT',
            defaultValue: false,
            description: 'Skip pre-flight system checks (not recommended for production)'
        )
        booleanParam(
            name: 'BOOTSTRAP_KEYSPACES',
            defaultValue: false,
            description: 'Run keyspace bootstrap after cluster is up'
        )
        booleanParam(
            name: 'ENABLE_TLS',
            defaultValue: true,
            description: 'Enable TLS for client and inter-node encryption'
        )
        booleanParam(
            name: 'DRY_RUN',
            defaultValue: false,
            description: 'Run ansible in check mode (no changes applied)'
        )
    }

    environment {
        ANSIBLE_HOST_KEY_CHECKING = 'False'
        ANSIBLE_STDOUT_CALLBACK    = 'yaml'
        ANSIBLE_RETRY_FILES_ENABLED = 'False'
        ANSIBLE_SSH_ARGS           = '-o ControlMaster=auto -o ControlPersist=60s -o StrictHostKeyChecking=no'
        SSH_CREDS_ID               = 'cassandra-ssh-key'          // Jenkins credential ID
        VAULT_PASS_FILE            = '/var/jenkins_home/.vault_pass' // Ansible Vault password file
        SLACK_CHANNEL              = '#cassandra-ops'
        DEPLOY_TIMEOUT             = '3600'   // 1 hour max per stage
    }

    options {
        buildDiscarder(logRotator(numToKeepStr: '30'))
        timeout(time: 4, unit: 'HOURS')
        timestamps()
        ansiColor('xterm')
    }

    stages {

        // ──────────────────────────────────────────
        stage('Validate Parameters') {
        // ──────────────────────────────────────────
            steps {
                script {
                    echo "=== Cassandra Cluster Deployment ==="
                    echo "Action          : ${params.ACTION}"
                    echo "Cassandra Ver   : ${params.CASSANDRA_VERSION}"
                    echo "Inventory       : ${params.INVENTORY}"
                    echo "TLS Enabled     : ${params.ENABLE_TLS}"
                    echo "Dry Run         : ${params.DRY_RUN}"

                    if (params.ACTION in ['rolling-restart', 'decommission-node'] && params.TARGET_NODE == '') {
                        echo "WARN: No TARGET_NODE set — operation will apply to ALL nodes sequentially."
                    }

                    if (!fileExists(params.INVENTORY)) {
                        error("Inventory file not found: ${params.INVENTORY}")
                    }
                }
            }
        }

        // ──────────────────────────────────────────
        stage('Pre-flight Checks') {
        // ──────────────────────────────────────────
            when {
                expression { !params.SKIP_PREFLIGHT }
            }
            steps {
                withCredentials([sshUserPrivateKey(credentialsId: env.SSH_CREDS_ID,
                                                   keyFileVariable: 'SSH_KEY')]) {
                    sh """
                        export ANSIBLE_PRIVATE_KEY_FILE=\$SSH_KEY
                        ansible all \\
                            -i ${params.INVENTORY} \\
                            -m ping \\
                            --timeout=30
                    """
                    sh """
                        export ANSIBLE_PRIVATE_KEY_FILE=\$SSH_KEY
                        ansible all \\
                            -i ${params.INVENTORY} \\
                            -m shell \\
                            -a 'df -h / && free -h && nproc' \\
                            --timeout=30
                    """
                }
            }
        }

        // ──────────────────────────────────────────
        stage('System Tuning') {
        // ──────────────────────────────────────────
            when {
                expression { params.ACTION == 'deploy' }
            }
            steps {
                withCredentials([sshUserPrivateKey(credentialsId: env.SSH_CREDS_ID,
                                                   keyFileVariable: 'SSH_KEY')]) {
                    sh """
                        export ANSIBLE_PRIVATE_KEY_FILE=\$SSH_KEY
                        ansible-playbook \\
                            -i ${params.INVENTORY} \\
                            ansible/playbooks/system_tuning.yml \\
                            --vault-password-file ${env.VAULT_PASS_FILE} \\
                            ${params.DRY_RUN ? '--check' : ''} \\
                            -v
                    """
                }
            }
        }

        // ──────────────────────────────────────────
        stage('Install Cassandra') {
        // ──────────────────────────────────────────
            when {
                expression { params.ACTION == 'deploy' }
            }
            steps {
                withCredentials([sshUserPrivateKey(credentialsId: env.SSH_CREDS_ID,
                                                   keyFileVariable: 'SSH_KEY')]) {
                    sh """
                        export ANSIBLE_PRIVATE_KEY_FILE=\$SSH_KEY
                        ansible-playbook \\
                            -i ${params.INVENTORY} \\
                            ansible/playbooks/install.yml \\
                            --vault-password-file ${env.VAULT_PASS_FILE} \\
                            -e cassandra_version=${params.CASSANDRA_VERSION} \\
                            ${params.DRY_RUN ? '--check' : ''} \\
                            -v
                    """
                }
            }
        }

        // ──────────────────────────────────────────
        stage('Configure Cluster') {
        // ──────────────────────────────────────────
            when {
                expression { params.ACTION == 'deploy' }
            }
            steps {
                withCredentials([sshUserPrivateKey(credentialsId: env.SSH_CREDS_ID,
                                                   keyFileVariable: 'SSH_KEY')]) {
                    sh """
                        export ANSIBLE_PRIVATE_KEY_FILE=\$SSH_KEY
                        ansible-playbook \\
                            -i ${params.INVENTORY} \\
                            ansible/playbooks/configure.yml \\
                            --vault-password-file ${env.VAULT_PASS_FILE} \\
                            -e cassandra_version=${params.CASSANDRA_VERSION} \\
                            -e enable_tls=${params.ENABLE_TLS} \\
                            ${params.DRY_RUN ? '--check' : ''} \\
                            -v
                    """
                }
            }
        }

        // ──────────────────────────────────────────
        stage('Start Seed Nodes') {
        // ──────────────────────────────────────────
            when {
                allOf {
                    expression { params.ACTION == 'deploy' }
                    expression { !params.DRY_RUN }
                }
            }
            steps {
                withCredentials([sshUserPrivateKey(credentialsId: env.SSH_CREDS_ID,
                                                   keyFileVariable: 'SSH_KEY')]) {
                    sh """
                        export ANSIBLE_PRIVATE_KEY_FILE=\$SSH_KEY
                        ansible-playbook \\
                            -i ${params.INVENTORY} \\
                            ansible/playbooks/start_seeds.yml \\
                            --vault-password-file ${env.VAULT_PASS_FILE} \\
                            -v
                    """
                }
                // Allow seeds to form gossip ring before non-seeds join
                echo "Waiting 90 seconds for seed nodes to form gossip ring..."
                sleep(time: 90, unit: 'SECONDS')
            }
        }

        // ──────────────────────────────────────────
        stage('Start Non-Seed Nodes') {
        // ──────────────────────────────────────────
            when {
                allOf {
                    expression { params.ACTION == 'deploy' }
                    expression { !params.DRY_RUN }
                }
            }
            steps {
                withCredentials([sshUserPrivateKey(credentialsId: env.SSH_CREDS_ID,
                                                   keyFileVariable: 'SSH_KEY')]) {
                    sh """
                        export ANSIBLE_PRIVATE_KEY_FILE=\$SSH_KEY
                        ansible-playbook \\
                            -i ${params.INVENTORY} \\
                            ansible/playbooks/start_nonseed.yml \\
                            --vault-password-file ${env.VAULT_PASS_FILE} \\
                            -v
                    """
                }
                echo "Waiting 120 seconds for non-seed nodes to bootstrap..."
                sleep(time: 120, unit: 'SECONDS')
            }
        }

        // ──────────────────────────────────────────
        stage('Rolling Restart') {
        // ──────────────────────────────────────────
            when {
                expression { params.ACTION == 'rolling-restart' }
            }
            steps {
                withCredentials([sshUserPrivateKey(credentialsId: env.SSH_CREDS_ID,
                                                   keyFileVariable: 'SSH_KEY')]) {
                    sh """
                        export ANSIBLE_PRIVATE_KEY_FILE=\$SSH_KEY
                        ansible-playbook \\
                            -i ${params.INVENTORY} \\
                            ansible/playbooks/rolling_restart.yml \\
                            --vault-password-file ${env.VAULT_PASS_FILE} \\
                            ${params.TARGET_NODE ? "-l ${params.TARGET_NODE}" : ''} \\
                            -e restart_delay=60 \\
                            -v
                    """
                }
            }
        }

        // ──────────────────────────────────────────
        stage('Verify Cluster Health') {
        // ──────────────────────────────────────────
            when {
                expression { !params.DRY_RUN }
                expression { params.ACTION in ['deploy', 'rolling-restart', 'verify'] }
            }
            steps {
                withCredentials([sshUserPrivateKey(credentialsId: env.SSH_CREDS_ID,
                                                   keyFileVariable: 'SSH_KEY')]) {
                    sh """
                        export ANSIBLE_PRIVATE_KEY_FILE=\$SSH_KEY
                        ansible-playbook \\
                            -i ${params.INVENTORY} \\
                            ansible/playbooks/verify.yml \\
                            --vault-password-file ${env.VAULT_PASS_FILE} \\
                            -v
                    """
                }
                // Run local verification script
                sh "bash scripts/verify_cluster.sh ${params.INVENTORY}"
            }
        }

        // ──────────────────────────────────────────
        stage('Bootstrap Keyspaces') {
        // ──────────────────────────────────────────
            when {
                allOf {
                    expression { params.BOOTSTRAP_KEYSPACES }
                    expression { !params.DRY_RUN }
                }
            }
            steps {
                withCredentials([sshUserPrivateKey(credentialsId: env.SSH_CREDS_ID,
                                                   keyFileVariable: 'SSH_KEY'),
                                 usernamePassword(credentialsId: 'cassandra-superuser',
                                                  usernameVariable: 'CASS_USER',
                                                  passwordVariable: 'CASS_PASS')]) {
                    sh """
                        export ANSIBLE_PRIVATE_KEY_FILE=\$SSH_KEY
                        ansible-playbook \\
                            -i ${params.INVENTORY} \\
                            ansible/playbooks/bootstrap_keyspaces.yml \\
                            --vault-password-file ${env.VAULT_PASS_FILE} \\
                            -e cassandra_admin_user=\$CASS_USER \\
                            -e cassandra_admin_pass=\$CASS_PASS \\
                            -v
                    """
                }
            }
        }
    }

    post {
        always {
            archiveArtifacts artifacts: 'ansible/**/*.retry', allowEmptyArchive: true
            script {
                def status = currentBuild.currentResult
                def color  = status == 'SUCCESS' ? 'good' : 'danger'
                def msg    = "${status}: Cassandra ${params.ACTION} — ${env.JOB_NAME} #${env.BUILD_NUMBER}"
                // Uncomment when Slack plugin is configured:
                // slackSend(channel: env.SLACK_CHANNEL, color: color, message: msg)
                echo "Build Result: ${msg}"
            }
        }
        failure {
            emailext(
                subject: "FAILED: Cassandra ${params.ACTION} — ${env.JOB_NAME}",
                body: "Build URL: ${env.BUILD_URL}\n\nCheck console output for details.",
                to: '$DEFAULT_RECIPIENTS'
            )
        }
    }
}
