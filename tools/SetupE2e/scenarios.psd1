@{
    # Scenarios are recorded interactions with the real setup scripts. Add steps in
    # the order the operator sees them; every Wait text must appear on screen.
    # Select moves the highlight to a matching item before pressing Enter, so
    # scenarios do not depend on account-specific list ordering.
    'azdo-smoke' = @{
        Provider    = 'azdo'
        Description = 'Starts Azure DevOps setup and stops at the repository mode choice without signing in.'
        Steps       = @(
            @{ Action = 'Wait'; Text = 'Set up a new application repository'; TimeoutSeconds = 180 }
            @{ Action = 'Capture'; Label = 'mode-choice' }
            @{ Action = 'Note'; Text = 'Smoke scenario reached the first prompt; start a separate interactive run to drive setup.' }
        )
    }

    # Requires a disposable project: the scenario creates pipelines, environments,
    # service connections and variable groups and reuses the signed-in account.
    'azdo-new-repository' = @{
        Provider    = 'azdo'
        Description    = 'Creates a new application repository with main+develop environments, TestSolution1, and direct publication.'
        SetupArguments = @('-ALM4DataverseRef', 'main')
        Steps       = @(
            @{ Action = 'Wait'; Text = 'Set up a new application repository' }
            @{ Action = 'Select'; Text = 'Set up a new application repository' }
            @{ Action = 'Wait'; Text = 'Use existing Azure login' }
            @{ Action = 'Select'; Text = 'Use existing Azure login' }
            @{ Action = 'Wait'; Text = 'Select an Azure DevOps organization' }
            @{ Action = 'Select'; Text = '{{azdo.organization}}' }
            @{ Action = 'Wait'; Text = 'Select the target Azure DevOps project' }
            @{ Action = 'Select'; Text = '{{azdo.project}}' }
            @{ Action = 'Wait'; Text = 'Select the main repository' }
            @{ Action = 'Select'; Text = 'Create a new repository' }
            @{ Action = 'Wait'; Text = 'Enter the name for the new main repository' }
            @{ Action = 'Type'; Text = '{{azdo.applicationRepositoryName}}' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'AnswerIfPresent'; Text = 'Create Azure Repos repository'; Keys = 'y{ENTER}'; TimeoutSeconds = 10 }
            @{ Action = 'Wait'; Text = 'Use ALM4Dataverse AzDO extension' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Select the shared repository' }
            @{ Action = 'Select'; Text = 'Use existing repository: {{azdo.sharedRepositoryName}}' }
            @{ Action = 'Wait'; Text = 'Choose the ALM4Dataverse version for this repository'; TimeoutSeconds = 120 }
            @{ Action = 'Select'; Text = "Keep following branch 'main'" }
            @{ Action = 'Assert'; Text = 'template version 15'; TimeoutSeconds = 10 }
            @{ Action = 'Assert'; Text = 'cannot generate a fixed release'; TimeoutSeconds = 10 }
            @{ Action = 'Wait'; Text = 'Preview changes'; TimeoutSeconds = 300 }
            @{ Action = 'Select'; Text = 'Define shared repository update strategy' }
            @{ Action = 'Wait'; Text = 'Preview changes'; TimeoutSeconds = 300 }
            @{ Action = 'Assert'; Text = 'no update is required'; TimeoutSeconds = 300 }
            @{ Action = 'Select'; Text = 'Choose branches and environments' }
            @{ Action = 'Wait'; Text = 'Choose a branching strategy' }
            @{ Action = 'Select'; Text = 'main + develop' }
            @{ Action = 'Wait'; Text = "Configure DEV environment for branch 'main' menu" }
            @{ Action = 'Select'; Text = 'Enable DEV environment - Not enabled' }
            @{ Action = 'Wait'; Text = 'Enable DEV environment (recommended)' }
            @{ Action = 'Select'; Text = 'Do not enable DEV environment' }
            @{ Action = 'Wait'; Text = "Target Deployment Environments for branch 'main'" }
            @{ Action = 'Select'; Text = 'Add an environment' }
            @{ Action = 'Wait'; Text = 'Configure a deployment environment menu' }
            @{ Action = 'Select'; Text = 'Dataverse environment' }
            @{ Action = 'Wait'; Text = '{{dataverse.prod.name}} -' }
            @{ Action = 'Select'; Text = '{{dataverse.prod.name}}' }
            @{ Action = 'Wait'; Text = 'Configure a deployment environment menu' }
            @{ Action = 'Select'; Text = 'Short name' }
            @{ Action = 'Wait'; Text = 'Enter a short name for this environment' }
            @{ Action = 'Type'; Text = 'PROD' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Credentials - Not configured' }
            @{ Action = 'Select'; Text = 'Credentials' }
            @{ Action = 'Wait'; Text = "Select Service Principal credentials for 'PROD'" }
            @{ Action = 'Select'; Text = 'Create new App Registration' }
            @{ Action = 'Wait'; Text = 'Select authentication type for the new service connection' }
            @{ Action = 'Select'; Text = 'Workload Identity Federation' }
            @{ Action = 'AnswerIfPresent'; Text = 'Create Entra app registration'; Keys = 'y{ENTER}'; TimeoutSeconds = 15 }
            @{ Action = 'Wait'; Text = 'Credentials - WIF' }
            @{ Action = 'Select'; Text = 'Service account' }
            @{ Action = 'Wait'; Text = "Select Dataverse Service Account for 'PROD'" }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Service Account UPN' }
            @{ Action = 'Type'; Text = '{{serviceAccount}}' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Select'; Text = 'Service account business unit' }
            @{ Action = 'Wait'; Text = 'Select the service account business unit'; TimeoutSeconds = 30 }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'AnswerIfPresent'; Text = 'scheduled COMPARE runs'; Keys = 'n{ENTER}'; TimeoutSeconds = 10 }
            @{ Action = 'Wait'; Text = 'Done - Ready' }
            @{ Action = 'Select'; Text = 'Done - Ready' }
            @{ Action = 'Wait'; Text = "Target Deployment Environments for branch 'main'" }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'AnswerIfPresent'; Text = 'scheduled COMPARE runs'; Keys = 'n{ENTER}'; TimeoutSeconds = 10 }
            @{ Action = 'Wait'; Text = "Configure DEV environment for branch 'develop' menu" }
            @{ Action = 'Select'; Text = 'Enable DEV environment - Not enabled' }
            @{ Action = 'Wait'; Text = 'Enable DEV environment (recommended)' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = "Configure DEV environment for branch 'develop' menu" }
            @{ Action = 'Select'; Text = 'Dataverse environment' }
            @{ Action = 'Wait'; Text = '{{dataverse.dev.name}} -' }
            @{ Action = 'Select'; Text = '{{dataverse.dev.name}}' }
            @{ Action = 'Wait'; Text = "Configure DEV environment for branch 'develop' menu" }
            @{ Action = 'Select'; Text = 'Credentials' }
            @{ Action = 'Wait'; Text = "Select Service Principal credentials for 'Dev-develop'" }
            @{ Action = 'Select'; Text = 'Create new App Registration' }
            @{ Action = 'Wait'; Text = 'Select authentication type for the new service connection' }
            @{ Action = 'Select'; Text = 'Workload Identity Federation' }
            @{ Action = 'AnswerIfPresent'; Text = 'Create Entra app registration'; Keys = 'y{ENTER}'; TimeoutSeconds = 15 }
            @{ Action = 'Wait'; Text = 'Credentials - WIF' }
            @{ Action = 'Select'; Text = 'Service account' }
            @{ Action = 'Wait'; Text = "Select Dataverse Service Account for 'Dev-develop'" }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Service Account UPN' }
            @{ Action = 'Type'; Text = '{{serviceAccount}}' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Select'; Text = 'Service account business unit' }
            @{ Action = 'Wait'; Text = 'Select the service account business unit'; TimeoutSeconds = 30 }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'AnswerIfPresent'; Text = 'scheduled COMPARE runs'; Keys = 'n{ENTER}'; TimeoutSeconds = 10 }
            @{ Action = 'Wait'; Text = 'Done - Ready' }
            @{ Action = 'Select'; Text = 'Done - Ready' }
            @{ Action = 'Wait'; Text = "Target Deployment Environments for branch 'develop'" }
            @{ Action = 'Select'; Text = 'Add an environment' }
            @{ Action = 'Wait'; Text = 'Configure a deployment environment menu' }
            @{ Action = 'Select'; Text = 'Dataverse environment' }
            @{ Action = 'Wait'; Text = '{{dataverse.test.name}} -' }
            @{ Action = 'Select'; Text = '{{dataverse.test.name}}' }
            @{ Action = 'Wait'; Text = 'Configure a deployment environment menu' }
            @{ Action = 'Select'; Text = 'Short name' }
            @{ Action = 'Wait'; Text = 'Enter a short name for this environment' }
            @{ Action = 'Type'; Text = 'TEST' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Credentials - Not configured' }
            @{ Action = 'Select'; Text = 'Credentials' }
            @{ Action = 'Wait'; Text = "Select Service Principal credentials for 'TEST'" }
            @{ Action = 'Select'; Text = 'Create new App Registration' }
            @{ Action = 'Wait'; Text = 'Select authentication type for the new service connection' }
            @{ Action = 'Select'; Text = 'Workload Identity Federation' }
            @{ Action = 'AnswerIfPresent'; Text = 'Create Entra app registration'; Keys = 'y{ENTER}'; TimeoutSeconds = 15 }
            @{ Action = 'Wait'; Text = 'Credentials - WIF' }
            @{ Action = 'Select'; Text = 'Service account' }
            @{ Action = 'Wait'; Text = "Select Dataverse Service Account for 'TEST'" }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Service Account UPN' }
            @{ Action = 'Type'; Text = '{{serviceAccount}}' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Select'; Text = 'Service account business unit' }
            @{ Action = 'Wait'; Text = 'Select the service account business unit'; TimeoutSeconds = 30 }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'AnswerIfPresent'; Text = 'scheduled COMPARE runs'; Keys = 'n{ENTER}'; TimeoutSeconds = 10 }
            @{ Action = 'Wait'; Text = 'Done - Ready' }
            @{ Action = 'Select'; Text = 'Done - Ready' }
            @{ Action = 'Wait'; Text = "Target Deployment Environments for branch 'develop'" }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'AnswerIfPresent'; Text = 'scheduled COMPARE runs'; Keys = 'n{ENTER}'; TimeoutSeconds = 10 }
            @{ Action = 'Wait'; Text = "Enable Dataverse deployment validation during BUILD for branch 'main'"; TimeoutSeconds = 60 }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = "Enable Dataverse deployment validation during BUILD for branch 'develop'"; TimeoutSeconds = 60 }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Configure branches and environments'; TimeoutSeconds = 60 }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'AnswerIfPresent'; Text = 'scheduled COMPARE runs'; Keys = 'n{ENTER}'; TimeoutSeconds = 10 }
            @{ Action = 'Wait'; Text = 'Preview changes'; TimeoutSeconds = 300 }
            @{ Action = 'Select'; Text = 'Configure solutions' }
            @{ Action = 'Wait'; Text = 'Configure solution order'; TimeoutSeconds = 300 }
            @{ Action = 'Select'; Text = 'Add a solution' }
            @{ Action = 'Wait'; Text = 'Select a solution to add' }
            @{ Action = 'Select'; Text = '{{solutionName}}' }
            @{ Action = 'Wait'; Text = 'Configure solution order'; TimeoutSeconds = 60 }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'AnswerIfPresent'; Text = 'scheduled COMPARE runs'; Keys = 'n{ENTER}'; TimeoutSeconds = 10 }
            @{ Action = 'Wait'; Text = 'Preview changes'; TimeoutSeconds = 300 }
            @{ Action = 'Select'; Text = 'Choose publication method' }
            @{ Action = 'Wait'; Text = 'Which branch should receive the Azure DevOps changes' }
            @{ Action = 'Select'; Text = "Commit to 'develop'" }
            @{ Action = 'Wait'; Text = 'How should the Azure DevOps changes for branch' }
            @{ Action = 'Select'; Text = "Commit directly to 'develop'" }
            @{ Action = 'Wait'; Text = 'Preview changes'; TimeoutSeconds = 300 }
            @{ Action = 'Select'; Text = 'Preview changes' }
            @{ Action = 'Wait'; Text = 'Review Dataverse environment configuration'; TimeoutSeconds = 1200 }
            @{ Action = 'Capture'; Label = 'preview-changes' }
            @{ Action = 'Select'; Text = 'Done reviewing' }
            @{ Action = 'Wait'; Text = 'Apply changes'; TimeoutSeconds = 300 }
            @{ Action = 'Capture'; Label = 'ready-to-apply' }
            @{ Action = 'Select'; Text = 'Apply changes' }
            @{ Action = 'AnswerIfPresent'; Text = 'Warnings to review before applying'; Keys = '{DOWN}{ENTER}'; TimeoutSeconds = 5 }
            @{ Action = 'Wait'; Text = 'Apply these '; TimeoutSeconds = 120 }
            @{ Action = 'Keys'; Keys = 'y{ENTER}' }
            @{ Action = 'Wait'; Text = 'Ready to open'; TimeoutSeconds = 1200 }
            @{ Action = 'Capture'; Label = 'setup-complete' }
        )
    }

    # Requires the configured application repository to exist with a Dataverse solution
    # and Dataverse required. Toggles the requirement without applying changes so the
    # ALM-044 warning can be verified and the repository stays unchanged.
    'github-dataverse-requirement' = @{
        Provider       = 'github'
        Description    = 'Toggles Configure Dataverse requirement off and back on without applying, verifying the ALM-044 warning and the separate requirement step.'
        SetupArguments = @('-ALM4DataverseRef', 'main')
        Steps          = @(
            @{ Action = 'Wait'; Text = 'Configure an existing repository'; TimeoutSeconds = 180 }
            @{ Action = 'Select'; Text = 'Configure an existing repository' }
            @{ Action = 'Wait'; Text = 'Use existing GitHub login' }
            @{ Action = 'Select'; Text = 'Use existing GitHub login' }
            @{ Action = 'Wait'; Text = 'Use existing Azure login' }
            @{ Action = 'Select'; Text = 'Use existing Azure login' }
            @{ Action = 'Sleep'; Milliseconds = 1000 }
            @{ Action = 'Wait'; Text = 'Select the repository to set up ALM4Dataverse in'; TimeoutSeconds = 300 }
            @{ Action = 'Sleep'; Milliseconds = 1500 }
            @{ Action = 'Select'; Text = 'Use existing repository: {{github.owner}}/{{github.applicationRepository}}' }
            @{ Action = 'Wait'; Text = 'Choose the ALM4Dataverse version for this repository'; TimeoutSeconds = 180 }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }
            @{ Action = 'Assert'; Text = 'Configure Dataverse requirement'; TimeoutSeconds = 60 }
            @{ Action = 'Select'; Text = 'Configure Dataverse requirement' }
            @{ Action = 'Wait'; Text = 'Dataverse requirement'; TimeoutSeconds = 60 }
            @{ Action = 'Assert'; Text = 'Requires Dataverse | Yes'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Requires Dataverse' }
            @{ Action = 'Wait'; Text = 'Must every configured Power Platform environment include Dataverse?'; TimeoutSeconds = 30 }
            @{ Action = 'Type'; Text = 'n' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Requires Dataverse | No'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 120 }
            @{ Action = 'Assert'; Text = '[ALM-044]'; TimeoutSeconds = 60 }
            @{ Action = 'Capture'; Label = 'dataverse-requirement-warning' }
            @{ Action = 'Select'; Text = 'Configure Dataverse requirement' }
            @{ Action = 'Wait'; Text = 'Dataverse requirement'; TimeoutSeconds = 30 }
            @{ Action = 'Assert'; Text = 'Requires Dataverse | No'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Requires Dataverse' }
            @{ Action = 'Wait'; Text = 'Must every configured Power Platform environment include Dataverse?'; TimeoutSeconds = 30 }
            @{ Action = 'Type'; Text = 'y' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Requires Dataverse | Yes'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 120 }
            @{ Action = 'Select'; Text = 'Exit without applying changes' }
            @{ Action = 'Wait'; Text = 'Exit setup without applying changes?'; TimeoutSeconds = 30 }
            @{ Action = 'Type'; Text = 'y' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'GitHub setup exited before applying changes.'; TimeoutSeconds = 120 }
            @{ Action = 'Capture'; Label = 'exited-without-applying' }
        )
    }

    # Requires an existing configured repository and leaves shared resources
    # unchanged. Exercises the guided infrastructure-module scaffold against the real
    # setup working tree without applying the generated files.
    'github-scaffold-projects' = @{
        Provider    = 'github'
        Description = 'Scaffolds a Bicep infrastructure module starter from Advanced > Bicep and Terraform modules, then exits without applying changes.'
        SetupArguments = @('-ALM4DataverseRef', 'main')
        Steps       = @(
            @{ Action = 'Wait'; Text = 'Configure an existing repository'; TimeoutSeconds = 180 }
            @{ Action = 'Select'; Text = 'Configure an existing repository' }
            @{ Action = 'Wait'; Text = 'Use existing GitHub login' }
            @{ Action = 'Select'; Text = 'Use existing GitHub login' }
            @{ Action = 'Wait'; Text = 'Use existing Azure login' }
            @{ Action = 'Select'; Text = 'Use existing Azure login' }
            @{ Action = 'Sleep'; Milliseconds = 1000 }
            @{ Action = 'Wait'; Text = 'Select the repository to set up ALM4Dataverse in'; TimeoutSeconds = 300 }
            @{ Action = 'Sleep'; Milliseconds = 1500 }
            @{ Action = 'Select'; Text = 'Use existing repository: {{github.owner}}/{{github.applicationRepository}}' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }
            @{ Action = 'Select'; Text = 'Advanced - GitHub OIDC subjects' }
            @{ Action = 'Wait'; Text = 'Advanced GitHub settings'; TimeoutSeconds = 120 }
            @{ Action = 'Select'; Text = 'Bicep and Terraform modules' }
            @{ Action = 'Wait'; Text = 'Add a module'; TimeoutSeconds = 120 }
            @{ Action = 'Select'; Text = 'Scaffold Bicep module' }
            @{ Action = 'Wait'; Text = 'Infrastructure module folder (repository-relative)'; TimeoutSeconds = 60 }
            @{ Action = 'Type'; Text = 'infrastructure/e2e-scaffold' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Deployment scope'; TimeoutSeconds = 60 }
            @{ Action = 'Select'; Text = 'resourceGroup' }
            @{ Action = 'Wait'; Text = 'Configured modules'; TimeoutSeconds = 120 }
            @{ Action = 'Assert'; Text = 'infrastructure/e2e-scaffold/m'; TimeoutSeconds = 30 }
            @{ Action = 'Capture'; Label = 'scaffold-module' }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'Advanced GitHub settings'; TimeoutSeconds = 60 }
            @{ Action = 'Select'; Text = 'Back to setup' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 120 }
            @{ Action = 'Select'; Text = 'Exit without applying changes' }
            @{ Action = 'Wait'; Text = 'Exit setup without applying changes?'; TimeoutSeconds = 30 }
            @{ Action = 'Type'; Text = 'y' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'GitHub setup exited before applying changes.'; TimeoutSeconds = 120 }
        )
    }

    # Requires the configured application repository to exist with no ALM4Dataverse
    # settings, and the shared repository fork to be disposable. App Registration
    # creation writes to Entra ID immediately and is not deferred until Apply.
    'github-existing-repository' = @{
        Provider    = 'github'
        Description = 'Configures an existing empty GitHub repository with main+develop environments, TestSolution1, WIF credentials, and direct publication to develop.'
        Steps       = @(
            @{ Action = 'Wait'; Text = 'Configure an existing repository'; TimeoutSeconds = 180 }
            @{ Action = 'Select'; Text = 'Configure an existing repository' }
            @{ Action = 'Wait'; Text = 'Use existing GitHub login' }
            @{ Action = 'Select'; Text = 'Use existing GitHub login' }
            @{ Action = 'Wait'; Text = 'Use existing Azure login' }
            @{ Action = 'Select'; Text = 'Use existing Azure login' }
            @{ Action = 'Sleep'; Milliseconds = 1000 }
            @{ Action = 'Wait'; Text = 'Select the repository to set up ALM4Dataverse in'; TimeoutSeconds = 300 }
            @{ Action = 'Sleep'; Milliseconds = 1500 }
            @{ Action = 'Select'; Text = 'Use existing repository: {{github.owner}}/{{github.applicationRepository}}' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }
            @{ Action = 'Select'; Text = 'Select shared workflow repository' }
            @{ Action = 'Wait'; Text = 'Select shared workflow repository'; TimeoutSeconds = 180 }
            @{ Action = 'Select'; Text = 'Use existing fork: {{github.sharedRepository}}' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }
            @{ Action = 'Select'; Text = 'Define shared repository update strategy' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }

            @{ Action = 'Select'; Text = 'Choose branches and environments' }
            @{ Action = 'Wait'; Text = 'Configure deployment branch mappings'; TimeoutSeconds = 60 }
            @{ Action = 'Select'; Text = 'Add a branch mapping' }
            @{ Action = 'Wait'; Text = 'Branch name' }
            @{ Action = 'Type'; Text = 'develop' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = "Configure DEV environment for branch 'develop' menu" }
            @{ Action = 'Select'; Text = 'Enable DEV environment - Not enabled' }
            @{ Action = 'Wait'; Text = 'Enable DEV environment (recommended)' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = "Configure DEV environment for branch 'develop' menu" }
            @{ Action = 'Select'; Text = 'Dataverse environment' }
            @{ Action = 'Wait'; Text = "Select the DEV Dataverse environment for branch 'develop'" }
            @{ Action = 'Select'; Text = '{{dataverse.dev.name}} (' }
            @{ Action = 'Wait'; Text = 'Credentials - Not configured' }
            @{ Action = 'Select'; Text = 'Credentials' }
            @{ Action = 'Wait'; Text = "Select App Registration credentials for 'Dev-develop'" }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Select authentication type for the new App Registration' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Credentials - WIF - {{github.applicationRepository}} - Dev-develop - deployment'; TimeoutSeconds = 180 }
            @{ Action = 'Sleep'; Milliseconds = 1000 }
            @{ Action = 'Select'; Text = 'Service account' }
            @{ Action = 'Wait'; Text = "Select Dataverse Service Account for 'Dev-develop'" }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Service Account UPN' }
            @{ Action = 'Type'; Text = '{{serviceAccount}}' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Done - Ready' }
            @{ Action = 'Select'; Text = 'Done - Ready' }
            @{ Action = 'Sleep'; Milliseconds = 2000 }
            @{ Action = 'Wait'; Text = "Target deployment environments for branch 'develop'" }
            @{ Action = 'Select'; Text = 'Add an environment' }
            @{ Action = 'Wait'; Text = "Configure deployment environment for branch 'develop' menu" }
            @{ Action = 'Select'; Text = 'Dataverse environment' }
            @{ Action = 'Wait'; Text = "Select a Dataverse environment for branch 'develop'" }
            @{ Action = 'Select'; Text = '{{dataverse.test.name}} (' }
            @{ Action = 'Wait'; Text = "Configure deployment environment for branch 'develop' menu" }
            @{ Action = 'Select'; Text = 'Short name' }
            @{ Action = 'Wait'; Text = 'Enter a short name for this environment' }
            @{ Action = 'Type'; Text = 'TEST' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Credentials - Not configured' }
            @{ Action = 'Select'; Text = 'Credentials' }
            @{ Action = 'Wait'; Text = "Select App Registration credentials for 'TEST'" }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Select authentication type for the new App Registration' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Credentials - WIF - {{github.applicationRepository}} - TEST - deployment'; TimeoutSeconds = 180 }
            @{ Action = 'Sleep'; Milliseconds = 1000 }
            @{ Action = 'Select'; Text = 'Service account' }
            @{ Action = 'Wait'; Text = "Select Dataverse Service Account for 'TEST'" }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Service Account UPN' }
            @{ Action = 'Type'; Text = '{{serviceAccount}}' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Done - Ready' }
            @{ Action = 'Select'; Text = 'Done - Ready' }
            @{ Action = 'Sleep'; Milliseconds = 2000 }
            @{ Action = 'Wait'; Text = "Target deployment environments for branch 'develop'" }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = "Enable Dataverse deployment validation during BUILD for branch 'develop'" }
            @{ Action = 'Type'; Text = 'n' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Configure deployment branch mappings' }

            @{ Action = 'Select'; Text = 'Edit a branch mapping' }
            @{ Action = 'Wait'; Text = 'Select branch mapping to edit' }
            @{ Action = 'Select'; Text = 'main' }
            @{ Action = 'Wait'; Text = 'Edit deployment environments' }
            @{ Action = 'Select'; Text = 'Edit deployment environments' }
            @{ Action = 'Wait'; Text = "Target deployment environments for branch 'main'" }
            @{ Action = 'Select'; Text = 'Add an environment' }
            @{ Action = 'Wait'; Text = "Configure deployment environment for branch 'main' menu" }
            @{ Action = 'Select'; Text = 'Dataverse environment' }
            @{ Action = 'Wait'; Text = "Select a Dataverse environment for branch 'main'" }
            @{ Action = 'Select'; Text = '{{dataverse.prod.name}} (' }
            @{ Action = 'Wait'; Text = "Configure deployment environment for branch 'main' menu" }
            @{ Action = 'Select'; Text = 'Short name' }
            @{ Action = 'Wait'; Text = 'Enter a short name for this environment' }
            @{ Action = 'Type'; Text = 'PROD' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Credentials - Not configured' }
            @{ Action = 'Select'; Text = 'Credentials' }
            @{ Action = 'Wait'; Text = "Select App Registration credentials for 'PROD'" }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Select authentication type for the new App Registration' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Credentials - WIF - {{github.applicationRepository}} - PROD - deployment'; TimeoutSeconds = 180 }
            @{ Action = 'Sleep'; Milliseconds = 1000 }
            @{ Action = 'Select'; Text = 'Service account' }
            @{ Action = 'Wait'; Text = "Select Dataverse Service Account for 'PROD'" }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Service Account UPN' }
            @{ Action = 'Type'; Text = '{{serviceAccount}}' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Done - Ready' }
            @{ Action = 'Select'; Text = 'Done - Ready' }
            @{ Action = 'Sleep'; Milliseconds = 2000 }
            @{ Action = 'Wait'; Text = "Target deployment environments for branch 'main'" }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'Edit deployment environments' }
            @{ Action = 'Sleep'; Milliseconds = 2000 }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'Configure deployment branch mappings' }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }

            @{ Action = 'Select'; Text = 'Configure solutions' }
            @{ Action = 'Wait'; Text = 'Select your DEV environment' }
            @{ Action = 'Select'; Text = 'Use existing environment: {{dataverse.dev.name}}' }
            @{ Action = 'Wait'; Text = 'Configure solution order'; TimeoutSeconds = 300 }
            @{ Action = 'Select'; Text = 'Add a solution' }
            @{ Action = 'Wait'; Text = 'Select a solution to add' }
            @{ Action = 'Select'; Text = '{{solutionName}}' }
            @{ Action = 'Wait'; Text = 'Configure solution order' }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }

            @{ Action = 'Select'; Text = 'Configure data' }
            @{ Action = 'Wait'; Text = 'Configure configuration data' }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }

            @{ Action = 'Select'; Text = 'Advanced - GitHub OIDC subjects' }
            @{ Action = 'Wait'; Text = 'Advanced GitHub settings' }
            @{ Action = 'Select'; Text = 'GitHub OIDC subject format' }
            @{ Action = 'Wait'; Text = 'GitHub OIDC subject format for' }
            @{ Action = 'Select'; Text = 'Immutable subjects (recommended)' }
            @{ Action = 'Wait'; Text = 'Advanced GitHub settings' }
            @{ Action = 'Select'; Text = 'Back to setup' }
            @{ Action = 'Sleep'; Milliseconds = 1000 }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }

            @{ Action = 'Select'; Text = 'Choose publication method' }
            @{ Action = 'Wait'; Text = 'Which branch should receive the GitHub changes' }
            @{ Action = 'Select'; Text = "Commit to 'develop'" }
            @{ Action = 'Wait'; Text = 'How should the GitHub changes for branch' }
            @{ Action = 'Select'; Text = "Commit directly to 'develop'" }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }
            @{ Action = 'Select'; Text = 'Preview changes' }
            @{ Action = 'Wait'; Text = 'Preview setup changes'; TimeoutSeconds = 1200 }
            @{ Action = 'Capture'; Label = 'preview-changes' }
            @{ Action = 'Select'; Text = 'Done reviewing' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }
            @{ Action = 'Capture'; Label = 'ready-to-apply' }

            @{ Action = 'Select'; Text = 'Apply changes' }
            @{ Action = 'AnswerIfPresent'; Text = 'Warnings to review before applying'; Keys = '{DOWN}{ENTER}'; TimeoutSeconds = 5 }
            @{ Action = 'Wait'; Text = 'Apply these '; TimeoutSeconds = 120 }
            @{ Action = 'Keys'; Keys = 'y{ENTER}' }
            @{ Action = 'Wait'; Text = 'Ready to open'; TimeoutSeconds = 1800 }
            @{ Action = 'Capture'; Label = 'setup-complete' }
        )
    }

    # Requires the configured application repository to keep its existing main
    # branch, DEV environment and TEST deployment, with a scripts folder containing
    # e2e-post-deploy.ps1 and a shared repository custom-hooks/e2e-pre-build.ps1.
    # The scenario edits one solution's advanced settings, adds a packaged asset and
    # hooks, applies the change, and opens that solution again from the setup-map
    # subitem to prove the direct solution action path.
    'github-solutions-advanced-settings' = @{
        Provider    = 'github'
        Description = 'Edits global and per-solution Solution Checker settings plus other advanced solution settings, configures a packaged hook and a shared [alm] hook, then reopens the solution from the setup map. Requires an existing configured repository and accepts the suggested shared-repository update strategy.'
        Steps       = @(
            @{ Action = 'Wait'; Text = 'Configure an existing repository'; TimeoutSeconds = 180 }
            @{ Action = 'Select'; Text = 'Configure an existing repository' }
            @{ Action = 'Wait'; Text = 'Use existing GitHub login' }
            @{ Action = 'Select'; Text = 'Use existing GitHub login' }
            @{ Action = 'Wait'; Text = 'Use existing Azure login' }
            @{ Action = 'Select'; Text = 'Use existing Azure login' }
            @{ Action = 'Sleep'; Milliseconds = 1000 }
            @{ Action = 'Wait'; Text = 'Select the repository to set up ALM4Dataverse in'; TimeoutSeconds = 300 }
            @{ Action = 'Sleep'; Milliseconds = 1500 }
            @{ Action = 'Select'; Text = 'Use existing repository: {{github.owner}}/{{github.applicationRepository}}' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }

            @{ Action = 'Select'; Text = 'Define shared repository update strategy' }
            # The test fork may diverge from the selected ref. Leave it unchanged so a
            # validation run never rewrites the shared repository history.
            @{ Action = 'AnswerIfPresent'; Text = 'Choose how to update shared workflow repository'; Keys = '{DOWN}{DOWN}{ENTER}'; TimeoutSeconds = 180 }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 300 }

            @{ Action = 'Select'; Text = 'Choose publication method' }
            @{ Action = 'Wait'; Text = 'How should the GitHub changes for branch' }
            @{ Action = 'Select'; Text = "Commit directly to 'main'" }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }

            # Complete the earlier steps first: revisiting a step can change the
            # inputs a later completed step depends on and invalidate it.
            @{ Action = 'Select'; Text = 'Choose branches and environments' }
            @{ Action = 'Wait'; Text = 'Configure deployment branch mappings'; TimeoutSeconds = 120 }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 300 }
            @{ Action = 'Select'; Text = 'Configure environment settings' }
            @{ Action = 'Wait'; Text = 'Manage organization and Power Platform settings'; TimeoutSeconds = 120 }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 300 }

            @{ Action = 'Select'; Text = 'Configure solutions' }
            @{ Action = 'Wait'; Text = 'Select your DEV environment'; TimeoutSeconds = 60 }
            @{ Action = 'Sleep'; Milliseconds = 2000 }
            @{ Action = 'Select'; Text = 'Use existing environment: {{dataverse.dev.name}}' }
            @{ Action = 'Wait'; Text = 'Add a solution'; TimeoutSeconds = 120 }
            @{ Action = 'Sleep'; Milliseconds = 1000 }
            @{ Action = 'Capture'; Label = 'manage-solutions' }
            @{ Action = 'Select'; Text = '{{solutionName}}' }
            @{ Action = 'Wait'; Text = "Manage solution '{{solutionName}}'"; TimeoutSeconds = 60 }
            @{ Action = 'Capture'; Label = 'solution-actions' }
            @{ Action = 'Select'; Text = 'Advanced settings' }
            @{ Action = 'Wait'; Text = 'Deploy unmanaged package:'; TimeoutSeconds = 30 }
            @{ Action = 'Capture'; Label = 'advanced-settings' }

            @{ Action = 'Select'; Text = 'Service account config key:' }
            @{ Action = 'Wait'; Text = 'Enter a configuration key'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Enter a configuration key' }
            @{ Action = 'Wait'; Text = 'for example DataverseServiceAccountUpn' }
            @{ Action = 'Type'; Text = 'DataverseServiceAccountUpn' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Service account config key: DataverseServiceAccountUpn'; TimeoutSeconds = 30 }

            @{ Action = 'Select'; Text = 'Solution check override:' }
            @{ Action = 'Wait'; Text = 'Clear the per-solution override'; TimeoutSeconds = 30 }
            @{ Action = 'Capture'; Label = 'solution-check-override' }
            @{ Action = 'Select'; Text = 'Fail threshold:' }
            @{ Action = 'Wait'; Text = 'Fail when findings reach this severity'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'High' }
            @{ Action = 'Wait'; Text = 'Fail threshold: High'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Enabled:' }
            @{ Action = 'Select'; Text = 'Disabled' }
            @{ Action = 'Wait'; Text = 'Enabled: false'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'Deploy unmanaged package:'; TimeoutSeconds = 30 }

            @{ Action = 'Select'; Text = 'Code app publish method:' }
            @{ Action = 'Select'; Text = 'Use PAC code push after import' }
            @{ Action = 'Wait'; Text = 'Code app publish method: pac'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Code app publish method: pac' }
            @{ Action = 'Select'; Text = 'Patch the solution package before import (recommended)' }
            @{ Action = 'Wait'; Text = 'Code app publish method: solution'; TimeoutSeconds = 30 }

            @{ Action = 'Select'; Text = 'Code app paths:' }
            @{ Action = 'Select'; Text = 'Add or edit code app paths' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Code app paths: code-apps/portal'; TimeoutSeconds = 30 }

            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = "Manage solution '{{solutionName}}'"; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'Add a solution'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 300 }

            @{ Action = 'Select'; Text = 'Configure Solution Checker' }
            @{ Action = 'Wait'; Text = 'Fail threshold:'; TimeoutSeconds = 60 }
            @{ Action = 'Capture'; Label = 'solution-checker-global-menu' }
            @{ Action = 'Select'; Text = 'Enabled:' }
            @{ Action = 'Wait'; Text = 'Solution checking enabled (current:'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Enabled' }
            @{ Action = 'Wait'; Text = 'Enabled: true'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Fail threshold:' }
            @{ Action = 'Wait'; Text = 'Fail when findings reach this severity'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'High' }
            @{ Action = 'Wait'; Text = 'Fail threshold: High'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 300 }

            @{ Action = 'Select'; Text = 'Configure plug-ins, Code Apps and web resources' }
            @{ Action = 'Wait'; Text = 'Add a custom plug-in or web resource mapping'; TimeoutSeconds = 180 }
            @{ Action = 'Sleep'; Milliseconds = 1000 }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 300 }

            @{ Action = 'Select'; Text = 'Configure data' }
            @{ Action = 'Wait'; Text = 'Configure configuration data'; TimeoutSeconds = 180 }
            @{ Action = 'Sleep'; Milliseconds = 1000 }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 300 }

            @{ Action = 'Select'; Text = 'Configure assets and hooks' }
            @{ Action = 'Wait'; Text = 'Configure deployment assets and hooks'; TimeoutSeconds = 120 }
            @{ Action = 'Wait'; Text = 'Edit assets'; TimeoutSeconds = 60 }
            @{ Action = 'Select'; Text = 'Edit assets' }
            @{ Action = 'Wait'; Text = 'Add an asset'; TimeoutSeconds = 60 }
            @{ Action = 'Select'; Text = 'Add an asset' }
            @{ Action = 'Wait'; Text = 'Choose an asset file or folder - repository root'; TimeoutSeconds = 60 }
            @{ Action = 'Select'; Text = 'Open folder: scripts' }
            @{ Action = 'Wait'; Text = 'Use this folder: scripts'; TimeoutSeconds = 60 }
            @{ Action = 'Select'; Text = 'Use this folder: scripts' }
            @{ Action = 'Wait'; Text = 'Remove an asset'; TimeoutSeconds = 60 }
            @{ Action = 'Select'; Text = 'Back to assets and hooks' }
            @{ Action = 'Wait'; Text = 'Edit hook stage: postDeploy'; TimeoutSeconds = 60 }

            @{ Action = 'Select'; Text = 'Edit hook stage: postDeploy' }
            @{ Action = 'Wait'; Text = 'Add a script'; TimeoutSeconds = 60 }
            @{ Action = 'Select'; Text = 'Add a script' }
            @{ Action = 'Wait'; Text = 'Choose a postDeploy script'; TimeoutSeconds = 60 }
            @{ Action = 'Select'; Text = 'Browse repository files' }
            @{ Action = 'Wait'; Text = 'Choose a postDeploy script - repository root'; TimeoutSeconds = 60 }
            @{ Action = 'Select'; Text = 'Open folder: scripts' }
            @{ Action = 'Wait'; Text = 'Choose a postDeploy script - scripts'; TimeoutSeconds = 60 }
            @{ Action = 'Select'; Text = 'Select file: e2e-post-deploy.ps1' }
            @{ Action = 'Wait'; Text = 'Remove a script'; TimeoutSeconds = 60 }
            @{ Action = 'Select'; Text = 'Back to assets and hooks' }
            @{ Action = 'Wait'; Text = 'Edit hook stage: preBuild'; TimeoutSeconds = 60 }
            @{ Action = 'Select'; Text = 'Edit hook stage: preBuild' }
            @{ Action = 'Wait'; Text = 'Add a script'; TimeoutSeconds = 60 }
            @{ Action = 'Select'; Text = 'Add a script' }
            @{ Action = 'Wait'; Text = 'Choose a preBuild script'; TimeoutSeconds = 60 }
            @{ Action = 'Select'; Text = 'Use a shared [alm] script' }
            @{ Action = 'Wait'; Text = 'Shared [alm] script path'; TimeoutSeconds = 60 }
            @{ Action = 'Type'; Text = '[alm]/custom-hooks/e2e-pre-build.ps1' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Remove a script'; TimeoutSeconds = 60 }
            @{ Action = 'Select'; Text = 'Back to assets and hooks' }
            @{ Action = 'Wait'; Text = 'Edit assets'; TimeoutSeconds = 60 }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 300 }

            @{ Action = 'Select'; Text = '{{solutionName}} - service account: DataverseServiceAccountUpn' }
            @{ Action = 'Wait'; Text = "Manage solution '{{solutionName}}'"; TimeoutSeconds = 60 }
            @{ Action = 'Capture'; Label = 'solution-from-main-menu' }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 300 }

            @{ Action = 'Select'; Text = 'Advanced - GitHub OIDC subjects' }
            @{ Action = 'Wait'; Text = 'Advanced GitHub settings'; TimeoutSeconds = 120 }
            @{ Action = 'Select'; Text = 'Back to setup' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 300 }

            @{ Action = 'Select'; Text = 'Preview changes' }
            @{ Action = 'Wait'; Text = 'Preview setup changes'; TimeoutSeconds = 1200 }
            @{ Action = 'Capture'; Label = 'preview-changes' }
            @{ Action = 'Select'; Text = 'Done reviewing' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }

            @{ Action = 'Select'; Text = 'Apply changes' }
            @{ Action = 'AnswerIfPresent'; Text = 'Warnings to review before applying'; Keys = '{DOWN}{ENTER}'; TimeoutSeconds = 5 }
            @{ Action = 'Wait'; Text = 'Apply these '; TimeoutSeconds = 120 }
            @{ Action = 'Keys'; Keys = 'y{ENTER}' }
            @{ Action = 'Wait'; Text = 'Ready to open'; TimeoutSeconds = 1800 }
            @{ Action = 'Capture'; Label = 'setup-complete' }
        )
    }

    # Requires an existing configured repository and an unchanged shared repository.
    # Sets every runtime dependency as an explicit override equal to the shared default,
    # keeps the existing module entry, previews the change, and applies it. Run the reset
    # scenario afterwards to prove that reset removes the keys again.
    'github-runtime-dependencies' = @{
        Provider    = 'github'
        Description = 'Edits PAC, Node.js, PowerShell module and NuGet dependency overrides through the Advanced step, previews and applies them.'
        Steps       = @(
            @{ Action = 'Wait'; Text = 'Configure an existing repository'; TimeoutSeconds = 180 }
            @{ Action = 'Select'; Text = 'Configure an existing repository' }
            @{ Action = 'Wait'; Text = 'Use existing GitHub login' }
            @{ Action = 'Select'; Text = 'Use existing GitHub login' }
            @{ Action = 'Wait'; Text = 'Use existing Azure login' }
            @{ Action = 'Select'; Text = 'Use existing Azure login' }
            @{ Action = 'Sleep'; Milliseconds = 1000 }
            @{ Action = 'Wait'; Text = 'Select the repository to set up ALM4Dataverse in'; TimeoutSeconds = 300 }
            @{ Action = 'Sleep'; Milliseconds = 1500 }
            @{ Action = 'Select'; Text = 'Use existing repository: {{github.owner}}/{{github.applicationRepository}}' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }

            @{ Action = 'Select'; Text = 'Define shared repository update strategy' }
            @{ Action = 'AnswerIfPresent'; Text = 'Choose how to update shared workflow repository'; Keys = '{DOWN}{DOWN}{ENTER}'; TimeoutSeconds = 30 }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 300 }

            @{ Action = 'Select'; Text = 'Configure GitHub deployment strategy' }
            @{ Action = 'Wait'; Text = 'GitHub deployment strategy'; TimeoutSeconds = 60 }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 300 }

            # Revisit each saved target: an environment can have complete values but
            # still need its provider-configuration state confirmed before preview.
            @{ Action = 'Select'; Text = 'DEV:' }
            @{ Action = 'Wait'; Text = "Configure DEV environment for branch 'main'"; TimeoutSeconds = 120 }
            @{ Action = 'Select'; Text = 'Done - Ready' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 300 }

            @{ Action = 'Select'; Text = 'BUILD validation:' }
            @{ Action = 'Wait'; Text = "Configure BUILD validation for branch 'main'"; TimeoutSeconds = 120 }
            @{ Action = 'Select'; Text = 'Done - Ready' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 300 }

            @{ Action = 'Select'; Text = 'Deployment:' }
            @{ Action = 'Wait'; Text = 'Configure deployment environment'; TimeoutSeconds = 120 }
            @{ Action = 'Select'; Text = 'Done - Ready' }
            @{ Action = 'AnswerIfPresent'; Text = 'Include '; Keys = '{ENTER}'; TimeoutSeconds = 15 }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 300 }

            @{ Action = 'Select'; Text = 'Choose branches and environments' }
            @{ Action = 'Wait'; Text = 'Configure deployment branch mappings'; TimeoutSeconds = 120 }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 300 }

            @{ Action = 'Select'; Text = 'Advanced - GitHub OIDC subjects' }
            @{ Action = 'Wait'; Text = 'Advanced GitHub settings'; TimeoutSeconds = 120 }
            @{ Action = 'Capture'; Label = 'advanced-menu' }

            @{ Action = 'Select'; Text = 'PAC CLI version -' }
            @{ Action = 'Wait'; Text = 'PAC CLI version (current:'; TimeoutSeconds = 60 }
            @{ Action = 'Select'; Text = 'Set exact version' }
            @{ Action = 'Wait'; Text = 'Exact PAC CLI version'; TimeoutSeconds = 30 }
            @{ Action = 'Type'; Text = 'latest' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Sleep'; Milliseconds = 1000 }
            # The invalid attempt returns to the editor menu without changing the value.
            @{ Action = 'Select'; Text = 'Set exact version' }
            @{ Action = 'Wait'; Text = 'Exact PAC CLI version'; TimeoutSeconds = 30 }
            @{ Action = 'Type'; Text = '2.17.1' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'PAC CLI version (current: 2.17.1'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Back to advanced settings' }
            @{ Action = 'Wait'; Text = 'Advanced GitHub settings'; TimeoutSeconds = 30 }

            @{ Action = 'Select'; Text = 'Node.js version -' }
            @{ Action = 'Wait'; Text = 'Node.js version (current:'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Set version' }
            @{ Action = 'Wait'; Text = 'Node.js major or exact version'; TimeoutSeconds = 30 }
            @{ Action = 'Type'; Text = '26' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Node.js version (current: 26'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Back to advanced settings' }
            @{ Action = 'Wait'; Text = 'Advanced GitHub settings'; TimeoutSeconds = 30 }

            @{ Action = 'Select'; Text = 'PowerShell module dependencies -' }
            # The add action exists even when the repository has no module overrides.
            @{ Action = 'Wait'; Text = 'Add or update a module'; TimeoutSeconds = 60 }
            @{ Action = 'Capture'; Label = 'module-editor' }
            @{ Action = 'Select'; Text = 'Add or update a module' }
            @{ Action = 'Wait'; Text = 'Module name'; TimeoutSeconds = 30 }
            @{ Action = 'Type'; Text = 'Az.Accounts' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = "Version for module 'Az.Accounts'"; TimeoutSeconds = 30 }
            @{ Action = 'Type'; Text = '5.5.5' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Az.Accounts=5.5.5'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Back to advanced settings' }
            @{ Action = 'Wait'; Text = 'Advanced GitHub settings'; TimeoutSeconds = 30 }

            @{ Action = 'Select'; Text = 'NuGet dependencies -' }
            @{ Action = 'Wait'; Text = 'Add or update a package'; TimeoutSeconds = 60 }
            @{ Action = 'Select'; Text = 'Add or update a package' }
            @{ Action = 'Wait'; Text = 'NuGet package identifier'; TimeoutSeconds = 30 }
            @{ Action = 'Type'; Text = 'DotLiquid' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = "Version for package 'DotLiquid'"; TimeoutSeconds = 30 }
            @{ Action = 'Type'; Text = '2.3.260' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'DotLiquid=2.3.260'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Back to advanced settings' }
            @{ Action = 'Wait'; Text = 'Advanced GitHub settings'; TimeoutSeconds = 30 }

            @{ Action = 'Select'; Text = 'Back to setup' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 300 }

            @{ Action = 'Select'; Text = 'Choose publication method' }
            @{ Action = 'Wait'; Text = 'How should the GitHub changes for branch' }
            @{ Action = 'Select'; Text = "Commit directly to 'main'" }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }

            @{ Action = 'Select'; Text = 'Preview changes' }
            @{ Action = 'Wait'; Text = 'Review setup changes'; TimeoutSeconds = 180 }
            @{ Action = 'Sleep'; Milliseconds = 2000 }
            @{ Action = 'Capture'; Label = 'preview-changes' }
            @{ Action = 'Assert'; Text = 'Preview setup changes (7 actions)' }
            @{ Action = 'Assert'; Text = 'GitHub repository: {{github.owner}}/{{github.applicationRepository}}' }
            @{ Action = 'Assert'; Text = 'Branch: main (commit to branch)' }
            @{ Action = 'Assert'; Text = 'APPLY-CONFIG.yml' }
            @{ Action = 'Assert'; Text = 'BUILD.yml' }
            @{ Action = 'Assert'; Text = 'COMPARE.yml' }
            @{ Action = 'Assert'; Text = 'DEPLOY-main.yml' }
            @{ Action = 'Assert'; Text = 'EXPORT.yml' }
            @{ Action = 'Assert'; Text = 'IMPORT.yml' }
            @{ Action = 'Assert'; Text = 'alm-config.psd1' }
            @{ Action = 'Select'; Text = 'GitHub repository: {{github.owner}}/{{github.applicationRepository}} > Branch: main (commit to branch) > Update alm-config.psd1' }
            # Building the side-by-side rows takes longer than a fixed sleep, so wait
            # for the diff heading before capturing it.
            @{ Action = 'Wait'; Text = 'Repository file changes'; TimeoutSeconds = 120 }
            @{ Action = 'Capture'; Label = 'config-diff' }
            @{ Action = 'Sleep'; Milliseconds = 500 }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'AnswerIfPresent'; Text = 'Back to setup changes'; Keys = '{ENTER}'; TimeoutSeconds = 10 }
            @{ Action = 'Wait'; Text = 'Preview setup changes'; TimeoutSeconds = 60 }
            @{ Action = 'Select'; Text = 'Done reviewing' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }

            @{ Action = 'Select'; Text = 'Apply changes' }
            @{ Action = 'AnswerIfPresent'; Text = 'Warnings to review before applying'; Keys = '{DOWN}{ENTER}'; TimeoutSeconds = 5 }
            @{ Action = 'Wait'; Text = 'Apply these '; TimeoutSeconds = 120 }
            @{ Action = 'Keys'; Keys = 'y{ENTER}' }
            @{ Action = 'Wait'; Text = 'Ready to open'; TimeoutSeconds = 1800 }
            @{ Action = 'Capture'; Label = 'setup-complete' }
        )
    }

    # Run after github-runtime-dependencies against the same repository. Resets every
    # dependency item so the application keys are removed and shared defaults apply again.
    'github-runtime-dependencies-reset' = @{
        Provider    = 'github'
        Description = 'Resets PAC, Node.js, PowerShell module and NuGet overrides through the Advanced step and applies the removal.'
        Steps       = @(
            @{ Action = 'Wait'; Text = 'Configure an existing repository'; TimeoutSeconds = 180 }
            @{ Action = 'Select'; Text = 'Configure an existing repository' }
            @{ Action = 'Wait'; Text = 'Use existing GitHub login' }
            @{ Action = 'Select'; Text = 'Use existing GitHub login' }
            @{ Action = 'Wait'; Text = 'Use existing Azure login' }
            @{ Action = 'Select'; Text = 'Use existing Azure login' }
            @{ Action = 'Sleep'; Milliseconds = 1000 }
            @{ Action = 'Wait'; Text = 'Select the repository to set up ALM4Dataverse in'; TimeoutSeconds = 300 }
            @{ Action = 'Sleep'; Milliseconds = 1500 }
            @{ Action = 'Select'; Text = 'Use existing repository: {{github.owner}}/{{github.applicationRepository}}' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }

            @{ Action = 'Select'; Text = 'Define shared repository update strategy' }
            @{ Action = 'AnswerIfPresent'; Text = 'Choose how to update shared workflow repository'; Keys = '{DOWN}{DOWN}{ENTER}'; TimeoutSeconds = 180 }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 300 }

            @{ Action = 'Select'; Text = 'Choose publication method' }
            @{ Action = 'Wait'; Text = 'How should the GitHub changes for branch' }
            @{ Action = 'Select'; Text = "Commit directly to 'main'" }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }

            @{ Action = 'Select'; Text = 'Choose branches and environments' }
            @{ Action = 'Wait'; Text = 'Configure deployment branch mappings'; TimeoutSeconds = 120 }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 300 }

            @{ Action = 'Select'; Text = 'Configure environment settings' }
            @{ Action = 'Wait'; Text = 'Manage organization and Power Platform settings'; TimeoutSeconds = 120 }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 300 }

            @{ Action = 'Select'; Text = 'Configure solutions' }
            @{ Action = 'Wait'; Text = 'Configure solution order'; TimeoutSeconds = 120 }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 300 }

            @{ Action = 'Select'; Text = 'Configure Solution Checker' }
            @{ Action = 'Wait'; Text = 'Fail threshold:'; TimeoutSeconds = 60 }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 300 }

            @{ Action = 'Select'; Text = 'Configure plug-ins, Code Apps and web resources' }
            @{ Action = 'Wait'; Text = 'Add a custom plug-in or web resource mapping'; TimeoutSeconds = 180 }
            @{ Action = 'Sleep'; Milliseconds = 1000 }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 300 }

            @{ Action = 'Select'; Text = 'Configure data' }
            @{ Action = 'Wait'; Text = 'Configure configuration data'; TimeoutSeconds = 180 }
            @{ Action = 'Sleep'; Milliseconds = 1000 }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 300 }

            @{ Action = 'Select'; Text = 'Configure assets and hooks' }
            @{ Action = 'Wait'; Text = 'Configure deployment assets and hooks'; TimeoutSeconds = 120 }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 300 }

            @{ Action = 'Select'; Text = 'Advanced - GitHub OIDC subjects' }
            @{ Action = 'Wait'; Text = 'Advanced GitHub settings'; TimeoutSeconds = 120 }
            @{ Action = 'Select'; Text = 'PAC CLI version -' }
            @{ Action = 'Wait'; Text = 'PAC CLI version (current:'; TimeoutSeconds = 60 }
            @{ Action = 'Select'; Text = 'Reset to shared default' }
            @{ Action = 'Wait'; Text = 'PAC CLI version (current: not set'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Back to advanced settings' }
            @{ Action = 'Wait'; Text = 'Advanced GitHub settings'; TimeoutSeconds = 30 }

            @{ Action = 'Select'; Text = 'Node.js version -' }
            @{ Action = 'Wait'; Text = 'Node.js version (current:'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Reset to shared default' }
            @{ Action = 'Wait'; Text = 'Node.js version (current: not set'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Back to advanced settings' }
            @{ Action = 'Wait'; Text = 'Advanced GitHub settings'; TimeoutSeconds = 30 }

            @{ Action = 'Select'; Text = 'PowerShell module dependencies -' }
            @{ Action = 'Wait'; Text = 'Remove a module override'; TimeoutSeconds = 60 }
            @{ Action = 'Select'; Text = 'Reset module overrides to shared defaults' }
            @{ Action = 'Wait'; Text = 'Remove every module override and use the shared defaults?'; TimeoutSeconds = 30 }
            @{ Action = 'Keys'; Keys = 'y' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'PowerShell module dependencies'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Back to advanced settings' }
            @{ Action = 'Wait'; Text = 'Advanced GitHub settings'; TimeoutSeconds = 30 }

            @{ Action = 'Select'; Text = 'NuGet dependencies -' }
            @{ Action = 'Wait'; Text = 'Add or update a package'; TimeoutSeconds = 60 }
            @{ Action = 'Select'; Text = 'Reset NuGet overrides to shared defaults' }
            @{ Action = 'Wait'; Text = 'Remove every NuGet override and use the shared defaults?'; TimeoutSeconds = 30 }
            @{ Action = 'Keys'; Keys = 'y' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'NuGet dependencies'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Back to advanced settings' }
            @{ Action = 'Wait'; Text = 'Advanced GitHub settings'; TimeoutSeconds = 30 }

            @{ Action = 'Select'; Text = 'Back to setup' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 300 }

            @{ Action = 'Select'; Text = 'Preview changes' }
            @{ Action = 'Wait'; Text = 'Preview setup changes'; TimeoutSeconds = 1200 }
            @{ Action = 'Sleep'; Milliseconds = 2000 }
            @{ Action = 'Capture'; Label = 'preview-changes' }
            @{ Action = 'Select'; Text = 'GitHub repository: {{github.owner}}/{{github.applicationRepository}} > Branch: main (commit to branch) > Update alm-config.psd1' }
            # Building the side-by-side rows takes longer than a fixed sleep, so wait
            # for the diff heading before capturing it.
            @{ Action = 'Wait'; Text = 'Repository file changes'; TimeoutSeconds = 120 }
            @{ Action = 'Capture'; Label = 'config-diff' }
            @{ Action = 'Sleep'; Milliseconds = 500 }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'AnswerIfPresent'; Text = 'Back to setup changes'; Keys = '{ENTER}'; TimeoutSeconds = 10 }
            @{ Action = 'Wait'; Text = 'Preview setup changes'; TimeoutSeconds = 60 }
            @{ Action = 'Select'; Text = 'Done reviewing' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }

            @{ Action = 'Select'; Text = 'Apply changes' }
            @{ Action = 'AnswerIfPresent'; Text = 'Warnings to review before applying'; Keys = '{DOWN}{ENTER}'; TimeoutSeconds = 5 }
            @{ Action = 'Wait'; Text = 'Apply these '; TimeoutSeconds = 120 }
            @{ Action = 'Keys'; Keys = 'y{ENTER}' }
            @{ Action = 'Wait'; Text = 'Ready to open'; TimeoutSeconds = 1800 }
            @{ Action = 'Capture'; Label = 'setup-complete' }
        )
    }
    # Requires an existing configured repository and an unchanged shared repository.
    # Edits version, export, build and import/data tuning overrides through the Advanced
    # step, previews the alm-config.psd1 change and applies it with a direct commit.
    'github-build-export-tuning' = @{
        Provider    = 'github'
        Description = 'Edits build, export and deployment tuning through the Advanced step, previews and applies them.'
        Steps       = @(
            @{ Action = 'Wait'; Text = 'Configure an existing repository'; TimeoutSeconds = 180 }
            @{ Action = 'Select'; Text = 'Configure an existing repository' }
            @{ Action = 'Wait'; Text = 'Use existing GitHub login' }
            @{ Action = 'Select'; Text = 'Use existing GitHub login' }
            @{ Action = 'Wait'; Text = 'Use existing Azure login' }
            @{ Action = 'Select'; Text = 'Use existing Azure login' }
            @{ Action = 'Sleep'; Milliseconds = 1000 }
            @{ Action = 'Wait'; Text = 'Select the repository to set up ALM4Dataverse in'; TimeoutSeconds = 300 }
            @{ Action = 'Sleep'; Milliseconds = 1500 }
            @{ Action = 'Select'; Text = 'Use existing repository: {{github.owner}}/{{github.applicationRepository}}' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }

            @{ Action = 'Select'; Text = 'Define shared repository update strategy' }
            @{ Action = 'AnswerIfPresent'; Text = 'Choose how to update shared workflow repository'; Keys = '{DOWN}{DOWN}{ENTER}'; TimeoutSeconds = 180 }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 300 }

            @{ Action = 'Select'; Text = 'Choose publication method' }
            @{ Action = 'Wait'; Text = 'How should the GitHub changes for branch' }
            @{ Action = 'Select'; Text = "Commit directly to 'main'" }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }

            @{ Action = 'Select'; Text = 'Choose branches and environments' }
            @{ Action = 'Wait'; Text = 'Configure deployment branch mappings'; TimeoutSeconds = 120 }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 300 }

            @{ Action = 'Select'; Text = 'Advanced - GitHub OIDC subjects' }
            @{ Action = 'Wait'; Text = 'Advanced GitHub settings'; TimeoutSeconds = 120 }
            @{ Action = 'Capture'; Label = 'advanced-menu' }

            @{ Action = 'Select'; Text = 'Version base and branch overrides -' }
            @{ Action = 'Wait'; Text = 'Version base and branch overrides'; TimeoutSeconds = 60 }
            @{ Action = 'Capture'; Label = 'version-editor' }
            @{ Action = 'Select'; Text = 'Default version base:' }
            @{ Action = 'Wait'; Text = 'Default version base (current:'; TimeoutSeconds = 30 }
            @{ Action = 'Type'; Text = '2.0' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Default version base: 2.0'; TimeoutSeconds = 30 }

            @{ Action = 'Select'; Text = 'Branch version overrides:' }
            @{ Action = 'Wait'; Text = 'Add or update a branch override'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Add or update a branch override' }
            @{ Action = 'Wait'; Text = 'Branch name (full name'; TimeoutSeconds = 30 }
            @{ Action = 'Type'; Text = 'release/1.x' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = "MAJOR.MINOR version base for 'release/1.x'"; TimeoutSeconds = 30 }
            @{ Action = 'Type'; Text = '1.4' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Remove a branch override'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Back to version settings' }
            @{ Action = 'Wait'; Text = 'Version base and branch overrides'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'Advanced GitHub settings'; TimeoutSeconds = 30 }

            @{ Action = 'Select'; Text = 'Export concurrency -' }
            @{ Action = 'Wait'; Text = 'Maximum parallel exports:'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Maximum parallel exports:' }
            @{ Action = 'Wait'; Text = 'Maximum parallel exports (current:'; TimeoutSeconds = 30 }
            @{ Action = 'Type'; Text = '3' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Maximum parallel exports: 3'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'Advanced GitHub settings'; TimeoutSeconds = 30 }

            @{ Action = 'Select'; Text = 'Build concurrency, workarounds and version collision guard -' }
            @{ Action = 'Wait'; Text = 'Version collision guard:'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Version collision guard:' }
            @{ Action = 'Wait'; Text = 'Version collision guard (current:'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = '$false' }
            @{ Action = 'Wait'; Text = 'Version collision guard: $false'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'Advanced GitHub settings'; TimeoutSeconds = 30 }

            @{ Action = 'Select'; Text = 'Import timeout -' }
            @{ Action = 'Wait'; Text = 'Import timeout (seconds):'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Import timeout (seconds):' }
            @{ Action = 'Wait'; Text = 'Import timeout (seconds) (current:'; TimeoutSeconds = 30 }
            @{ Action = 'Type'; Text = '7200' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Import timeout (seconds): 7200'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'Advanced GitHub settings'; TimeoutSeconds = 30 }

            @{ Action = 'Select'; Text = 'Back to setup' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 300 }

            @{ Action = 'Select'; Text = 'Preview changes' }
            @{ Action = 'Wait'; Text = 'Preview setup changes'; TimeoutSeconds = 1200 }
            @{ Action = 'Capture'; Label = 'preview-changes' }
            @{ Action = 'Select'; Text = 'GitHub repository: {{github.owner}}/{{github.applicationRepository}} > Branch: main (commit to branch) > Update alm-config.psd1' }
            @{ Action = 'Wait'; Text = 'Repository file changes'; TimeoutSeconds = 120 }
            @{ Action = 'Capture'; Label = 'config-diff' }
            @{ Action = 'Sleep'; Milliseconds = 500 }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'AnswerIfPresent'; Text = 'Back to setup changes'; Keys = '{ENTER}'; TimeoutSeconds = 10 }
            @{ Action = 'Wait'; Text = 'Preview setup changes'; TimeoutSeconds = 60 }
            @{ Action = 'Select'; Text = 'Done reviewing' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }

            @{ Action = 'Select'; Text = 'Apply changes' }
            @{ Action = 'AnswerIfPresent'; Text = 'Warnings to review before applying'; Keys = '{DOWN}{ENTER}'; TimeoutSeconds = 5 }
            @{ Action = 'Wait'; Text = 'Apply these '; TimeoutSeconds = 120 }
            @{ Action = 'Keys'; Keys = 'y{ENTER}' }
            @{ Action = 'Wait'; Text = 'Ready to open'; TimeoutSeconds = 1800 }
            @{ Action = 'Capture'; Label = 'setup-complete' }
        )
    }

    # Run after github-build-export-tuning against the same repository. Resets every
    # override so the application keys are removed and shared defaults apply again.
    'github-build-export-tuning-reset' = @{
        Provider    = 'github'
        Description = 'Resets build, export and deployment tuning overrides through the Advanced step and applies the removal.'
        Steps       = @(
            @{ Action = 'Wait'; Text = 'Configure an existing repository'; TimeoutSeconds = 180 }
            @{ Action = 'Select'; Text = 'Configure an existing repository' }
            @{ Action = 'Wait'; Text = 'Use existing GitHub login' }
            @{ Action = 'Select'; Text = 'Use existing GitHub login' }
            @{ Action = 'Wait'; Text = 'Use existing Azure login' }
            @{ Action = 'Select'; Text = 'Use existing Azure login' }
            @{ Action = 'Sleep'; Milliseconds = 1000 }
            @{ Action = 'Wait'; Text = 'Select the repository to set up ALM4Dataverse in'; TimeoutSeconds = 300 }
            @{ Action = 'Sleep'; Milliseconds = 1500 }
            @{ Action = 'Select'; Text = 'Use existing repository: {{github.owner}}/{{github.applicationRepository}}' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }

            @{ Action = 'Select'; Text = 'Define shared repository update strategy' }
            @{ Action = 'AnswerIfPresent'; Text = 'Choose how to update shared workflow repository'; Keys = '{DOWN}{DOWN}{ENTER}'; TimeoutSeconds = 180 }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 300 }

            @{ Action = 'Select'; Text = 'Choose publication method' }
            @{ Action = 'Wait'; Text = 'How should the GitHub changes for branch' }
            @{ Action = 'Select'; Text = "Commit directly to 'main'" }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }

            @{ Action = 'Select'; Text = 'Choose branches and environments' }
            @{ Action = 'Wait'; Text = 'Configure deployment branch mappings'; TimeoutSeconds = 120 }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 300 }

            @{ Action = 'Select'; Text = 'Advanced - GitHub OIDC subjects' }
            @{ Action = 'Wait'; Text = 'Advanced GitHub settings'; TimeoutSeconds = 120 }

            @{ Action = 'Select'; Text = 'Version base and branch overrides -' }
            @{ Action = 'Wait'; Text = 'Version base and branch overrides'; TimeoutSeconds = 60 }
            @{ Action = 'Select'; Text = 'Branch version overrides:' }
            @{ Action = 'Wait'; Text = 'Clear all branch overrides'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Clear all branch overrides' }
            @{ Action = 'Wait'; Text = 'Remove every branch version override'; TimeoutSeconds = 30 }
            @{ Action = 'Keys'; Keys = 'y' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Add or update a branch override'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Back to version settings' }
            @{ Action = 'Wait'; Text = 'Version base and branch overrides'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Default version base:' }
            @{ Action = 'Wait'; Text = 'Default version base (current:'; TimeoutSeconds = 30 }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Default version base: 1.0 (default)'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'Advanced GitHub settings'; TimeoutSeconds = 30 }

            @{ Action = 'Select'; Text = 'Export concurrency -' }
            @{ Action = 'Wait'; Text = 'Maximum parallel exports:'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Maximum parallel exports:' }
            @{ Action = 'Wait'; Text = 'Maximum parallel exports (current:'; TimeoutSeconds = 30 }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Maximum parallel exports: 2 (default)'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'Advanced GitHub settings'; TimeoutSeconds = 30 }

            @{ Action = 'Select'; Text = 'Build concurrency, workarounds and version collision guard -' }
            @{ Action = 'Wait'; Text = 'Version collision guard:'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Version collision guard:' }
            @{ Action = 'Wait'; Text = 'Version collision guard (current:'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Use shipped default' }
            @{ Action = 'Wait'; Text = 'Version collision guard: $true (default)'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'Advanced GitHub settings'; TimeoutSeconds = 30 }

            @{ Action = 'Select'; Text = 'Import timeout -' }
            @{ Action = 'Wait'; Text = 'Import timeout (seconds):'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Import timeout (seconds):' }
            @{ Action = 'Wait'; Text = 'Import timeout (seconds) (current:'; TimeoutSeconds = 30 }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Import timeout (seconds): 10800 (default)'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'Advanced GitHub settings'; TimeoutSeconds = 30 }

            @{ Action = 'Select'; Text = 'Back to setup' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 300 }

            @{ Action = 'Select'; Text = 'Preview changes' }
            @{ Action = 'Wait'; Text = 'Preview setup changes'; TimeoutSeconds = 1200 }
            @{ Action = 'Select'; Text = 'GitHub repository: {{github.owner}}/{{github.applicationRepository}} > Branch: main (commit to branch) > Update alm-config.psd1' }
            @{ Action = 'Wait'; Text = 'Repository file changes'; TimeoutSeconds = 120 }
            @{ Action = 'Capture'; Label = 'config-diff' }
            @{ Action = 'Sleep'; Milliseconds = 500 }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'AnswerIfPresent'; Text = 'Back to setup changes'; Keys = '{ENTER}'; TimeoutSeconds = 10 }
            @{ Action = 'Wait'; Text = 'Preview setup changes'; TimeoutSeconds = 60 }
            @{ Action = 'Select'; Text = 'Done reviewing' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }

            @{ Action = 'Select'; Text = 'Apply changes' }
            @{ Action = 'AnswerIfPresent'; Text = 'Warnings to review before applying'; Keys = '{DOWN}{ENTER}'; TimeoutSeconds = 5 }
            @{ Action = 'Wait'; Text = 'Apply these '; TimeoutSeconds = 120 }
            @{ Action = 'Keys'; Keys = 'y{ENTER}' }
            @{ Action = 'Wait'; Text = 'Ready to open'; TimeoutSeconds = 1800 }
            @{ Action = 'Capture'; Label = 'setup-complete' }
        )
    }

    # Requires an existing configured repository and an unchanged shared repository.
    # Edits the static analysis exclusion table, npm and .NET form settings and list
    # overrides through the Advanced step, previews the alm-config.psd1 change and
    # applies it with a direct commit.
    'github-static-analysis' = @{
        Provider       = 'github'
        Description    = 'Edits static analysis exclusions and npm/.NET overrides through the Advanced step, previews and applies them.'
        SetupArguments = @('-ALM4DataverseRef', 'main')
        Steps          = @(
            @{ Action = 'Wait'; Text = 'Configure an existing repository'; TimeoutSeconds = 180 }
            @{ Action = 'Select'; Text = 'Configure an existing repository' }
            @{ Action = 'Wait'; Text = 'Use existing GitHub login' }
            @{ Action = 'Select'; Text = 'Use existing GitHub login' }
            @{ Action = 'Wait'; Text = 'Use existing Azure login' }
            @{ Action = 'Select'; Text = 'Use existing Azure login' }
            @{ Action = 'Sleep'; Milliseconds = 1000 }
            @{ Action = 'Wait'; Text = 'Select the repository to set up ALM4Dataverse in'; TimeoutSeconds = 300 }
            @{ Action = 'Sleep'; Milliseconds = 1500 }
            @{ Action = 'Select'; Text = 'Use existing repository: {{github.owner}}/{{github.applicationRepository}}' }
            @{ Action = 'Wait'; Text = 'Choose the ALM4Dataverse version for this repository'; TimeoutSeconds = 180 }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }

            @{ Action = 'Select'; Text = 'Advanced - GitHub OIDC subjects' }
            @{ Action = 'Wait'; Text = 'Advanced GitHub settings'; TimeoutSeconds = 120 }

            @{ Action = 'Select'; Text = 'Static analysis' }
            @{ Action = 'Wait'; Text = 'Add excluded project folder'; TimeoutSeconds = 60 }
            @{ Action = 'Capture'; Label = 'static-analysis-menu' }

            @{ Action = 'Select'; Text = 'Add excluded project folder' }
            @{ Action = 'Wait'; Text = 'Excluded project folder pattern (repository-relative, wildcards allowed)'; TimeoutSeconds = 30 }
            @{ Action = 'Type'; Text = 'legacy/*' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Sleep'; Milliseconds = 1000 }
            @{ Action = 'Wait'; Text = 'Add excluded project folder'; TimeoutSeconds = 30 }

            @{ Action = 'Select'; Text = 'Configure JavaScript and TypeScript checks' }
            @{ Action = 'Wait'; Text = 'Add required npm package'; TimeoutSeconds = 60 }
            @{ Action = 'Select'; Text = 'Lint script name' }
            @{ Action = 'Wait'; Text = 'Lint script name (current: lint)'; TimeoutSeconds = 30 }
            @{ Action = 'Type'; Text = 'verify-lint' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'verify-lint (override)'; TimeoutSeconds = 30 }

            @{ Action = 'Select'; Text = 'Add required npm package' }
            @{ Action = 'Sleep'; Milliseconds = 500 }
            @{ Action = 'Wait'; Text = 'Required npm package'; TimeoutSeconds = 30 }
            @{ Action = 'Type'; Text = 'eslint-plugin-react' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Additional required npm packages'; TimeoutSeconds = 30 }

            @{ Action = 'Select'; Text = 'Add ESLint config file' }
            @{ Action = 'Sleep'; Milliseconds = 500 }
            @{ Action = 'Wait'; Text = 'ESLint config file'; TimeoutSeconds = 30 }
            @{ Action = 'Type'; Text = 'eslint.config.custom.mjs' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Additional ESLint config files'; TimeoutSeconds = 30 }
            @{ Action = 'Capture'; Label = 'npm-editor' }
            @{ Action = 'Select'; Text = 'Back to static analysis' }
            @{ Action = 'Wait'; Text = 'Add excluded project folder'; TimeoutSeconds = 30 }

            @{ Action = 'Select'; Text = 'Configure .NET analyzer checks' }
            @{ Action = 'Sleep'; Milliseconds = 500 }
            @{ Action = 'Wait'; Text = 'Add accepted analysis mode'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Project file pattern' }
            @{ Action = 'Wait'; Text = 'Project file pattern (current: *.csproj)'; TimeoutSeconds = 30 }
            @{ Action = 'Type'; Text = '*.vbproj' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = '*.vbproj (override)'; TimeoutSeconds = 30 }

            @{ Action = 'Select'; Text = 'Add accepted analysis mode' }
            @{ Action = 'Sleep'; Milliseconds = 500 }
            @{ Action = 'Wait'; Text = 'Accepted analysis mode'; TimeoutSeconds = 30 }
            @{ Action = 'Type'; Text = 'Default' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Additional accepted analysis modes'; TimeoutSeconds = 30 }

            @{ Action = 'Select'; Text = 'Add required .NET analyzer package' }
            @{ Action = 'Sleep'; Milliseconds = 500 }
            @{ Action = 'Wait'; Text = 'Required .NET analyzer package'; TimeoutSeconds = 30 }
            @{ Action = 'Type'; Text = 'Microsoft.CodeAnalysis.NetAnalyzers' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Additional required .NET analyzer packages'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Back to static analysis' }
            @{ Action = 'Wait'; Text = 'Add excluded project folder'; TimeoutSeconds = 30 }
            @{ Action = 'Capture'; Label = 'static-analysis-edited' }

            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'Advanced GitHub settings'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Back to setup' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 300 }

            @{ Action = 'Select'; Text = 'Choose publication method' }
            @{ Action = 'Wait'; Text = 'How should the GitHub changes for branch' }
            @{ Action = 'Select'; Text = "Commit directly to 'main'" }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }

            @{ Action = 'Select'; Text = 'Preview changes' }
            @{ Action = 'Wait'; Text = 'Preview setup changes'; TimeoutSeconds = 1200 }
            @{ Action = 'Select'; Text = 'GitHub repository: {{github.owner}}/{{github.applicationRepository}} > Branch: main (commit to branch) > Update alm-config.psd1' }
            @{ Action = 'Wait'; Text = 'Repository file changes'; TimeoutSeconds = 120 }
            @{ Action = 'Capture'; Label = 'config-diff' }
            @{ Action = 'Sleep'; Milliseconds = 500 }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'AnswerIfPresent'; Text = 'Back to setup changes'; Keys = '{ENTER}'; TimeoutSeconds = 10 }
            @{ Action = 'Wait'; Text = 'Preview setup changes'; TimeoutSeconds = 60 }
            @{ Action = 'Select'; Text = 'Done reviewing' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }

            @{ Action = 'Select'; Text = 'Apply changes' }
            @{ Action = 'AnswerIfPresent'; Text = 'Warnings to review before applying'; Keys = '{DOWN}{ENTER}'; TimeoutSeconds = 5 }
            @{ Action = 'Wait'; Text = 'Apply these '; TimeoutSeconds = 120 }
            @{ Action = 'Keys'; Keys = 'y{ENTER}' }
            @{ Action = 'Wait'; Text = 'Ready to open'; TimeoutSeconds = 1800 }
            @{ Action = 'Capture'; Label = 'setup-complete' }
        )
    }

    # Run after github-static-analysis against the same repository. Resets every
    # static analysis override so the application block is removed and shared defaults apply.
    'github-static-analysis-reset' = @{
        Provider       = 'github'
        Description    = 'Resets static analysis exclusions and npm/.NET overrides through the Advanced step and applies the removal.'
        SetupArguments = @('-ALM4DataverseRef', 'main')
        Steps          = @(
            @{ Action = 'Wait'; Text = 'Configure an existing repository'; TimeoutSeconds = 180 }
            @{ Action = 'Select'; Text = 'Configure an existing repository' }
            @{ Action = 'Wait'; Text = 'Use existing GitHub login' }
            @{ Action = 'Select'; Text = 'Use existing GitHub login' }
            @{ Action = 'Wait'; Text = 'Use existing Azure login' }
            @{ Action = 'Select'; Text = 'Use existing Azure login' }
            @{ Action = 'Sleep'; Milliseconds = 1000 }
            @{ Action = 'Wait'; Text = 'Select the repository to set up ALM4Dataverse in'; TimeoutSeconds = 300 }
            @{ Action = 'Sleep'; Milliseconds = 1500 }
            @{ Action = 'Select'; Text = 'Use existing repository: {{github.owner}}/{{github.applicationRepository}}' }
            @{ Action = 'Wait'; Text = 'Choose the ALM4Dataverse version for this repository'; TimeoutSeconds = 180 }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }

            @{ Action = 'Select'; Text = 'Advanced - GitHub OIDC subjects' }
            @{ Action = 'Wait'; Text = 'Advanced GitHub settings'; TimeoutSeconds = 120 }

            @{ Action = 'Select'; Text = 'Static analysis' }
            @{ Action = 'Wait'; Text = 'Add excluded project folder'; TimeoutSeconds = 60 }
            @{ Action = 'Select'; Text = 'Reset all static analysis overrides' }
            @{ Action = 'Wait'; Text = 'Remove every explicit static analysis override and use the shared defaults?'; TimeoutSeconds = 30 }
            @{ Action = 'Keys'; Keys = 'y{ENTER}' }
            @{ Action = 'Sleep'; Milliseconds = 1000 }
            @{ Action = 'Wait'; Text = 'Add excluded project folder'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'Advanced GitHub settings'; TimeoutSeconds = 30 }
            @{ Action = 'Select'; Text = 'Back to setup' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 300 }

            @{ Action = 'Select'; Text = 'Choose publication method' }
            @{ Action = 'Wait'; Text = 'How should the GitHub changes for branch' }
            @{ Action = 'Select'; Text = "Commit directly to 'main'" }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }

            @{ Action = 'Select'; Text = 'Preview changes' }
            @{ Action = 'Wait'; Text = 'Preview setup changes'; TimeoutSeconds = 1200 }
            @{ Action = 'Select'; Text = 'GitHub repository: {{github.owner}}/{{github.applicationRepository}} > Branch: main (commit to branch) > Update alm-config.psd1' }
            @{ Action = 'Wait'; Text = 'Repository file changes'; TimeoutSeconds = 120 }
            @{ Action = 'Capture'; Label = 'config-diff' }
            @{ Action = 'Sleep'; Milliseconds = 500 }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'AnswerIfPresent'; Text = 'Back to setup changes'; Keys = '{ENTER}'; TimeoutSeconds = 10 }
            @{ Action = 'Wait'; Text = 'Preview setup changes'; TimeoutSeconds = 60 }
            @{ Action = 'Select'; Text = 'Done reviewing' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }

            @{ Action = 'Select'; Text = 'Apply changes' }
            @{ Action = 'AnswerIfPresent'; Text = 'Warnings to review before applying'; Keys = '{DOWN}{ENTER}'; TimeoutSeconds = 5 }
            @{ Action = 'Wait'; Text = 'Apply these '; TimeoutSeconds = 120 }
            @{ Action = 'Keys'; Keys = 'y{ENTER}' }
            @{ Action = 'Wait'; Text = 'Ready to open'; TimeoutSeconds = 1800 }
            @{ Action = 'Capture'; Label = 'setup-complete' }
        )
    }
    # Requires an existing configured repository with one data entry, a scripts
    # folder containing e2e-post-deploy.ps1, and scripts packaged in assets.
    'github-deployment-dependencies' = @{
        Provider       = 'github'
        Description    = 'Configures a data item dependency and a named postDeploy hook step in Advanced deployment order, previews the alm-config.psd1 change and applies it.'
        SetupArguments = @('-ALM4DataverseRef', 'main')
        Steps          = @(
            @{ Action = 'Wait'; Text = 'Configure an existing repository'; TimeoutSeconds = 180 }
            @{ Action = 'Select'; Text = 'Configure an existing repository' }
            @{ Action = 'Wait'; Text = 'Use existing GitHub login' }
            @{ Action = 'Select'; Text = 'Use existing GitHub login' }
            @{ Action = 'Wait'; Text = 'Use existing Azure login' }
            @{ Action = 'Select'; Text = 'Use existing Azure login' }
            @{ Action = 'Sleep'; Milliseconds = 1000 }
            @{ Action = 'Wait'; Text = 'Select the repository to set up ALM4Dataverse in'; TimeoutSeconds = 300 }
            @{ Action = 'Sleep'; Milliseconds = 1500 }
            @{ Action = 'Select'; Text = 'Use existing repository: {{github.owner}}/{{github.applicationRepository}}' }
            @{ Action = 'Wait'; Text = 'Choose the ALM4Dataverse version for this repository'; TimeoutSeconds = 180 }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }

            @{ Action = 'Select'; Text = 'Choose publication method' }
            @{ Action = 'Wait'; Text = 'How should the GitHub changes for branch' }
            @{ Action = 'Select'; Text = 'Commit directly to ''main''' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }

            @{ Action = 'Select'; Text = 'Choose branches and environments' }
            @{ Action = 'Wait'; Text = 'Configure branches and environments'; TimeoutSeconds = 120 }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 300 }

            @{ Action = 'Select'; Text = 'Advanced - GitHub OIDC subjects' }
            @{ Action = 'Wait'; Text = 'Advanced GitHub settings'; TimeoutSeconds = 120 }
            @{ Action = 'Select'; Text = 'Configure deployment order' }
            @{ Action = 'Wait'; Text = 'Configure deployment order'; TimeoutSeconds = 120 }
            @{ Action = 'Capture'; Label = 'deployment-order' }

            @{ Action = 'Select'; Text = 'Add named hook step' }
            @{ Action = 'Wait'; Text = 'Named hook step name'; TimeoutSeconds = 60 }
            @{ Action = 'Type'; Text = 'e2e-step' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Named hook script path'; TimeoutSeconds = 60 }
            @{ Action = 'Type'; Text = 'scripts/e2e-post-deploy.ps1' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Which hook stage should this named step run in?'; TimeoutSeconds = 60 }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Steps that must run first'; TimeoutSeconds = 60 }
            @{ Action = 'Type'; Text = 'phase:preDeploy' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Configure deployment order'; TimeoutSeconds = 60 }

            @{ Action = 'Select'; Text = 'Configuration data:' }
            @{ Action = 'Wait'; Text = 'Depends on for ''Configuration data:'; TimeoutSeconds = 60 }
            @{ Action = 'Type'; Text = 'phase:postImport' }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'Wait'; Text = 'Configure deployment order'; TimeoutSeconds = 60 }
            @{ Action = 'Capture'; Label = 'deployment-order-edited' }
            @{ Action = 'Select'; Text = 'Done' }
            @{ Action = 'Wait'; Text = 'Advanced GitHub settings'; TimeoutSeconds = 300 }
            @{ Action = 'Select'; Text = 'Back to setup' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 300 }

            @{ Action = 'Select'; Text = 'Preview changes' }
            @{ Action = 'Wait'; Text = 'Preview setup changes'; TimeoutSeconds = 1200 }
            @{ Action = 'Capture'; Label = 'preview-changes' }
            @{ Action = 'Select'; Text = 'GitHub repository: {{github.owner}}/{{github.applicationRepository}} > Branch: main (commit to branch) > Update alm-config.psd1' }
            @{ Action = 'Wait'; Text = 'Repository file changes'; TimeoutSeconds = 120 }
            @{ Action = 'Capture'; Label = 'config-diff' }
            @{ Action = 'Sleep'; Milliseconds = 500 }
            @{ Action = 'Keys'; Keys = '{ENTER}' }
            @{ Action = 'AnswerIfPresent'; Text = 'Back to setup changes'; Keys = '{ENTER}'; TimeoutSeconds = 10 }
            @{ Action = 'Wait'; Text = 'Preview setup changes'; TimeoutSeconds = 60 }
            @{ Action = 'Select'; Text = 'Done reviewing' }
            @{ Action = 'Wait'; Text = 'PREVIEW: Show project dashboard'; TimeoutSeconds = 600 }

            @{ Action = 'Select'; Text = 'Apply changes' }
            @{ Action = 'AnswerIfPresent'; Text = 'Warnings to review before applying'; Keys = '{DOWN}{ENTER}'; TimeoutSeconds = 5 }
            @{ Action = 'Wait'; Text = 'Apply these '; TimeoutSeconds = 120 }
            @{ Action = 'Keys'; Keys = 'y{ENTER}' }
            @{ Action = 'Wait'; Text = 'Ready to open'; TimeoutSeconds = 1800 }
            @{ Action = 'Capture'; Label = 'setup-complete' }
        )
    }
}
