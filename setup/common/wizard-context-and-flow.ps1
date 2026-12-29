function Set-SetupWizardContext {
    # Script-scoped navigation/help state; CurrentStepIndex is zero-based.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Title,
        [Parameter(Mandatory)][string[]]$StepNames,
        [Parameter(Mandatory)][int]$CurrentStepIndex,
        [Parameter()][switch]$IsNavigationMenu,
        [Parameter()][string]$HelpDocRelativePath,
        [Parameter()][string]$HelpRef
    )

    $script:SetupWizardContext = [pscustomobject]@{
        Title                 = $Title
        StepNames             = @($StepNames)
        CurrentStepIndex      = $CurrentStepIndex
        IsNavigationMenu      = [bool]$IsNavigationMenu
        HelpDocRelativePath   = $HelpDocRelativePath
        HelpRef               = $HelpRef
    }
    Clear-SetupPromptDocContext
}

function Set-SetupPhaseContext {
    # Phase indexes are zero-based and independent of the wizard's step context.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string[]]$PhaseNames,
        [Parameter(Mandatory)][int]$CurrentPhaseIndex
    )

    $script:SetupPhaseContext = [pscustomobject]@{
        PhaseNames         = @($PhaseNames)
        CurrentPhaseIndex  = $CurrentPhaseIndex
    }
}

function Clear-SetupPhaseContext {
    [CmdletBinding()]
    param()

    Remove-Variable -Name 'SetupPhaseContext' -Scope Script -ErrorAction SilentlyContinue
}

function Get-SetupPhaseContext {
    [CmdletBinding()]
    param()

    return (Get-Variable -Name 'SetupPhaseContext' -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
}

function Clear-SetupWizardContext {
    [CmdletBinding()]
    param()

    Remove-Variable -Name 'SetupWizardContext' -Scope Script -ErrorAction SilentlyContinue
}

function Get-SetupWizardContext {
    [CmdletBinding()]
    param()

    return (Get-Variable -Name 'SetupWizardContext' -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
}

function Get-SetupCurrentSectionMessage {
    [CmdletBinding()]
    param()

    return (Get-Variable -Name 'SetupCurrentSectionMessage' -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
}

function Set-SetupPromptDocContext {
    # Replaces the script-scoped documentation context; it does not display guidance.
    [CmdletBinding()]
    param(
        [Parameter()][string]$DocRelativePath,
        [Parameter()][string]$Ref
    )

    $script:SetupPromptDocContext = [pscustomobject]@{
        DocRelativePath = $DocRelativePath
        Ref             = $Ref
    }
}

function Clear-SetupPromptDocContext {
    [CmdletBinding()]
    param()

    Remove-Variable -Name 'SetupPromptDocContext' -Scope Script -ErrorAction SilentlyContinue
    Remove-Variable -Name 'SetupActivePromptHelpUrl' -Scope Script -ErrorAction SilentlyContinue
}

function Get-SetupPromptDocContext {
    [CmdletBinding()]
    param()

    return (Get-Variable -Name 'SetupPromptDocContext' -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
}

function Get-SetupPromptHelpContext {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][string]$DocRelativePath,
        [Parameter()][string]$Ref
    )

    $promptDocContext = Get-SetupPromptDocContext
    $wizardContext = Get-SetupWizardContext
    $effectiveDocRelativePath = $DocRelativePath
    $effectiveRef = $Ref

    if ([string]::IsNullOrWhiteSpace($effectiveDocRelativePath)) {
        if ($promptDocContext -and -not [string]::IsNullOrWhiteSpace($promptDocContext.DocRelativePath)) {
            $effectiveDocRelativePath = [string]$promptDocContext.DocRelativePath
            if ([string]::IsNullOrWhiteSpace($effectiveRef)) {
                $effectiveRef = [string]$promptDocContext.Ref
            }
        }
        elseif ($wizardContext -and -not [string]::IsNullOrWhiteSpace($wizardContext.HelpDocRelativePath)) {
            $effectiveDocRelativePath = [string]$wizardContext.HelpDocRelativePath
        }
        else {
            $defaultHelpDocRelativePath = Get-Variable -Name 'SetupDefaultHelpDocRelativePath' -Scope Script -ValueOnly -ErrorAction SilentlyContinue
            $effectiveDocRelativePath = [string]$defaultHelpDocRelativePath
        }
    }

    if ([string]::IsNullOrWhiteSpace($effectiveRef) -and $wizardContext) {
        $effectiveRef = [string]$wizardContext.HelpRef
    }
    if ([string]::IsNullOrWhiteSpace($effectiveRef) -and $promptDocContext) {
        $effectiveRef = [string]$promptDocContext.Ref
    }
    if (-not [string]::IsNullOrWhiteSpace($effectiveRef)) {
        $scriptRef = [string](Get-Variable -Name 'ALM4DataverseRef' -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
        $documentationRef = [string](Get-Variable -Name 'Alm4DataverseDocumentationRef' -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
        # Prompts pass the initial setup ref explicitly. After selecting a shared
        # repository with a different ref, follow the resolved documentation source
        # instead of letting the stale initial ref override it.
        if (
            -not [string]::IsNullOrWhiteSpace($scriptRef) -and
            $effectiveRef -eq $scriptRef -and
            -not [string]::IsNullOrWhiteSpace($documentationRef)
        ) {
            $effectiveRef = $documentationRef
        }
    }
    if ([string]::IsNullOrWhiteSpace($effectiveDocRelativePath)) {
        return $null
    }

    return [pscustomobject]@{
        DocRelativePath = $effectiveDocRelativePath
        Ref             = (Get-Alm4DataverseDocumentationRef -Ref $effectiveRef)
    }
}

function Get-SetupPromptHelpUrl {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][string]$DocRelativePath,
        [Parameter()][string]$Ref
    )

    $helpContext = Get-SetupPromptHelpContext -DocRelativePath $DocRelativePath -Ref $Ref
    if (-not $helpContext) {
        return ''
    }

    return Get-Alm4DataverseDocUrl -RelativePath $helpContext.DocRelativePath -Ref $helpContext.Ref
}

function Get-SetupActivePromptHelpUrl {
    [CmdletBinding()]
    [OutputType([string])]
    param()

    return [string](Get-Variable -Name 'SetupActivePromptHelpUrl' -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
}

function Request-SetupWizardBack {
    # Navigation is an exception protocol so nested prompts can unwind to the wizard.
    [CmdletBinding()]
    param()

    throw ([System.InvalidOperationException]::new('__ALM4DATAVERSE_WIZARD_BACK__'))
}

function Test-IsSetupWizardBackException {
    # Match the exact marker and exception type, including reflection-wrapped errors.
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][System.Exception]$Exception
    )

    $current = $Exception
    while ($null -ne $current) {
        if ($current -is [System.InvalidOperationException] -and $current.Message -eq '__ALM4DATAVERSE_WIZARD_BACK__') {
            return $true
        }

        $current = $current.InnerException
    }

    return $false
}

function Request-SetupWizardCancel {
    # Cancels the current nested wizard without completing its active step. The
    # exception protocol lets an optional step leave the wizard from its own action.
    [CmdletBinding()]
    param()

    throw ([System.InvalidOperationException]::new('__ALM4DATAVERSE_WIZARD_CANCEL__'))
}

function Test-IsSetupWizardCancelException {
    # Match the exact marker and exception type, including reflection-wrapped errors.
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][System.Exception]$Exception
    )

    $current = $Exception
    while ($null -ne $current) {
        if ($current -is [System.InvalidOperationException] -and $current.Message -eq '__ALM4DATAVERSE_WIZARD_CANCEL__') {
            return $true
        }

        $current = $current.InnerException
    }

    return $false
}

function New-SetupHeroPanel {
    # Despite the legacy name this returns plain banner text, not a Spectre panel.
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Message
    )

    Initialize-SpectreConsole

    return "ALM4Dataverse Setup - $Message"
}

function New-SetupTipsPanel {
    [CmdletBinding()]
    param()

    Initialize-SpectreConsole

    $tipLines = @(
        '- Use Up and Down arrows to move through prompts.',
        '- Press Enter to confirm the highlighted option.',
        '- Press Esc to return to the setup menu; Esc on the main menu cancels setup.',
        '- Longer lists automatically enable search so you can type to filter.',
        '- The wizard navigation menu appears after each step so you can go back before applying changes.'
    )

    return (New-SpectrePanel -Content ([Spectre.Console.Markup]::new(('[grey]' + (($tipLines | ForEach-Object { ConvertTo-SpectreMarkupLiteral -Text $_ }) -join '[/]' + [Environment]::NewLine + '[grey]') + '[/]'))) -Header 'Controls and flow' -BorderColor 'grey42' -Expand)
}

function Write-SetupDashboard {
    # Prefer a native full-width bar; hosts without cursor APIs get an inline banner.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Message,
        [Parameter()][switch]$IncludeTrailingSpacer,
        [Parameter()][switch]$ShowProductBrand
    )

    Initialize-SpectreConsole

    if (-not (Write-SetupConsoleBar -Text (New-SetupHeroPanel -Message $Message) -ForegroundColor ([ConsoleColor]::Black) -BackgroundColor ([ConsoleColor]::Gray) -AdvanceCursor)) {
        $heroText = "[black on grey]$(ConvertTo-SpectreMarkupLiteral -Text (New-SetupHeroPanel -Message $Message))[/]"
        [Spectre.Console.AnsiConsole]::MarkupLine($heroText)
    }

    if ($ShowProductBrand) {
        $productVersion = [string](Get-Variable -Name 'ALM4DataverseVersion' -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
        if ([string]::IsNullOrWhiteSpace($productVersion)) {
            $productVersion = 'Development'
        }

        $brandIconRows = @(
            '⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀'
            '⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⢀⣠⣤⣶⣶⣶⣶⣶⣤⣄⡀⠀⠀⠀⠀⠀⠀⠀⠀⢀⣠⣤⣶⣶⣶⣶⣦⣤⣀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀'
            '⠀⠀⠀⠀⠀⠀⠀⠀⣠⣶⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣦⣄⠀⠀⠀⠀⣠⣾⣿⣿⣿⣿⡿⢿⣿⣿⣿⣿⣿⣦⡄⠀⠀⠀⠀⠀⠀⠀⠀'
            '⠀⠀⠀⠀⠀⠀⠀⣴⡿⠟⠛⡛⠻⠿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣷⣄⢠⣾⣿⣿⣿⣿⡿⠟⠓⠀⠙⣿⣿⣿⣿⣿⣿⣦⠀⠀⠀⠀⠀⠀⠀'
            '⠀⠀⠀⠀⠀⠀⡜⡕⢌⠌⡂⡂⠅⠂⠀⠉⠻⢿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⠋⣠⣶⣏⣠⣾⣿⣧⡈⢻⣿⣿⣿⣇⠀⠀⠀⠀⠀⠀'
            '⠀⠀⠀⠀⠀⠀⢕⢜⡔⡕⡕⡕⠀⠀⠀⠀⠀⠈⠻⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⠇⢰⣿⣿⣿⣿⣿⣿⣿⣷⠀⢿⣿⣿⣿⠀⠀⠀⠀⠀⠀'
            '⠀⠀⠀⠀⠀⠐⣝⢮⡺⣜⢮⣂⠀⠀⠀⠀⠀⠀⠀⠈⠻⣿⣿⣿⣿⣿⣿⣿⣿⡿⢻⣿⣿⣿⣿⣿⣿⣿⣿⠿⣿⣿⣿⣿⠃⠀⠀⠀⠀⠀'
            '⠀⠀⠀⠀⠀⠀⢯⣗⣟⣮⣗⣗⡄⠀⠀⠀⠀⠀⢀⢄⠢⡊⡻⣿⣿⣿⣿⣿⣿⣧⠈⢿⣿⣿⣿⣿⣿⣿⠏⢠⣿⣿⣿⣿⠀⠀⠀⠀⠀⠀'
            '⠀⠀⠀⠀⠀⠀⠘⣷⣻⣾⢾⣳⡿⣵⢦⢤⣔⢖⡵⡱⡕⡕⡜⡜⣻⣿⣿⣿⣿⣿⣷⣄⡉⠛⠻⣿⡏⣁⣴⣿⣿⣿⣿⠃⠀⠀⠀⠀⠀⠀'
            '⠀⠀⠀⠀⠀⠀⠀⠘⢿⢿⣿⣿⣿⣟⣿⣽⣞⣯⢯⣻⢮⣫⢞⠮⠂⠈⢿⣿⣿⣿⣿⣿⣿⣿⣷⣿⣿⣿⣿⣿⣿⡿⠃⠀⠀⠀⠀⠀⠀⠀'
            '⠀⠀⠀⠀⠀⠀⠀⠀⠀⠙⠿⣿⣿⣿⣿⣿⣽⣯⣿⣽⣽⠞⠉⠀⠀⠀⠀⠈⠻⢿⣿⣿⣿⣿⣿⣿⣿⣿⣿⠿⠋⠀⠀⠀⠀⠀⠀⠀⠀⠀'
            '⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠉⠙⠛⠛⠛⠛⠋⠉⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠈⠉⠛⠛⠛⠛⠛⠉⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀'
        )
        $brandNameRowIndex = 4
        $brandVersionRowIndex = 6
        $brandVersionMarkup = '[grey]' +
            (ConvertTo-SpectreMarkupLiteral -Text $productVersion) +
            '[/]'
        for ($brandRowIndex = 0; $brandRowIndex -lt $brandIconRows.Count; $brandRowIndex++) {
            $brandRowMarkup = '[bold green]' + $brandIconRows[$brandRowIndex] + '[/]'
            if ($brandRowIndex -eq $brandNameRowIndex) {
                $brandRowMarkup += '    [bold]ALM4Dataverse[/]'
            }
            elseif ($brandRowIndex -eq $brandVersionRowIndex) {
                $brandRowMarkup += "    $brandVersionMarkup"
            }
            [Spectre.Console.AnsiConsole]::MarkupLine($brandRowMarkup)
        }
    }

    if ($IncludeTrailingSpacer) {
        [Spectre.Console.AnsiConsole]::WriteLine()
    }
}

function Test-IsUserInterruptException {
    # Inspect wrappers because async/reflection calls can hide the cancellation type.
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][System.Exception]$Exception
    )

    $current = $Exception
    while ($null -ne $current) {
        if (
            $current -is [System.Management.Automation.PipelineStoppedException] -or
            $current -is [System.OperationCanceledException] -or
            $current -is [System.Threading.Tasks.TaskCanceledException]
        ) {
            return $true
        }

        $current = $current.InnerException
    }

    return $false
}

function Get-SetupWizardStepInputSignature {
    # Only steps that opt in using an InputSignature property have a signature.
    # A scriptblock is evaluated on demand; a static value is returned as text.
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][object]$Step
    )

    if (@($Step.PSObject.Properties.Name) -notcontains 'InputSignature') {
        return $null
    }

    $signature = $Step.InputSignature
    if ($signature -is [scriptblock]) {
        $signature = & $signature
    }
    if ($null -eq $signature) {
        return ''
    }

    return [string]$signature
}

function Get-SetupWizardStepUnavailableReason {
    <#
    .SYNOPSIS
        Returns the reason a setup step is unavailable, evaluating scriptblocks.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][object]$Step)

    if (@($Step.PSObject.Properties.Name) -notcontains 'UnavailableReason') {
        return ''
    }
    $reason = $Step.UnavailableReason
    if ($reason -is [scriptblock]) {
        $reason = & $reason
    }
    if ($null -eq $reason) {
        return ''
    }
    return (([string]$reason -replace '\s+', ' ').Trim())
}

function Get-SetupWizardStepUnavailableWarning {
    <#
    .SYNOPSIS
        Returns the warning for an unavailable step that has configured data, evaluating scriptblocks.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][object]$Step)

    if (@($Step.PSObject.Properties.Name) -notcontains 'UnavailableWarning') {
        return ''
    }
    $warning = $Step.UnavailableWarning
    if ($warning -is [scriptblock]) {
        $warning = & $warning
    }
    if ($null -eq $warning) {
        return ''
    }
    return (([string]$warning -replace '\s+', ' ').Trim())
}

function Get-SetupWizardStepBooleanValue {
    <#
    .SYNOPSIS
    Gets a Boolean setup-step property, evaluating scriptblocks on demand.
    .PARAMETER Step
    Setup step that supplies the optional Boolean property.
    .PARAMETER PropertyName
    IsLocked or IsComplete.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][object]$Step,
        [Parameter(Mandatory)][string]$PropertyName
    )

    if (@($Step.PSObject.Properties.Name) -notcontains $PropertyName) {
        return $false
    }

    $value = $Step.$PropertyName
    if ($value -is [scriptblock]) {
        $value = & $value
    }

    return [bool]$value
}

function Sync-SetupWizardStepState {
    <#
    .SYNOPSIS
    Refreshes wizard locks and dynamic completion for setup steps.
    .PARAMETER Steps
    Ordered setup steps.
    .PARAMETER CompletedSteps
    Mutable completion state for each step.
    .PARAMETER LockedSteps
    Mutable lock state for each step.
    .PARAMETER CompletedStepSignatures
    Mutable signatures for completed steps.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Steps,
        [Parameter(Mandatory)][AllowEmptyCollection()][bool[]]$CompletedSteps,
        [Parameter(Mandatory)][AllowEmptyCollection()][bool[]]$LockedSteps,
        [Parameter(Mandatory)][object]$CompletedStepSignatures
    )

    for ($stepIndex = 0; $stepIndex -lt $Steps.Count; $stepIndex++) {
        $wasLocked = $LockedSteps[$stepIndex]
        $isLocked = Get-SetupWizardStepBooleanValue -Step $Steps[$stepIndex] -PropertyName 'IsLocked'
        $LockedSteps[$stepIndex] = $isLocked

        if ($isLocked) {
            if (-not $wasLocked -or -not $CompletedSteps[$stepIndex]) {
                $CompletedSteps[$stepIndex] = $true
                $CompletedStepSignatures[$stepIndex] = Get-SetupWizardStepInputSignature -Step $Steps[$stepIndex]
            }
            continue
        }

        if ($wasLocked) {
            $CompletedSteps[$stepIndex] = Get-SetupWizardStepBooleanValue -Step $Steps[$stepIndex] -PropertyName 'IsComplete'
            $CompletedStepSignatures[$stepIndex] = if ($CompletedSteps[$stepIndex]) {
                Get-SetupWizardStepInputSignature -Step $Steps[$stepIndex]
            }
            else {
                $null
            }
            continue
        }

        $stepProperties = @($Steps[$stepIndex].PSObject.Properties.Name)
        if (
            -not $CompletedSteps[$stepIndex] -and
            $stepProperties -contains 'IsComplete' -and
            $Steps[$stepIndex].IsComplete -is [scriptblock] -and
            (Get-SetupWizardStepBooleanValue -Step $Steps[$stepIndex] -PropertyName 'IsComplete')
        ) {
            $CompletedSteps[$stepIndex] = $true
            $CompletedStepSignatures[$stepIndex] = Get-SetupWizardStepInputSignature -Step $Steps[$stepIndex]
        }
    }
}

function Get-SetupCommandBinding {
    <#
    .SYNOPSIS
        Resolves a setup command for use inside a closure.
    .DESCRIPTION
        A closure created with GetNewClosure can only resolve commands from its
        captured session state, so callers bind the command before creating the
        closure and invoke the returned CommandInfo. A global function wins when
        one exists, which keeps test doubles that replace Function:\global: names
        effective; otherwise the normal script-scope function is returned.
    .PARAMETER Name
        Command name defined by the setup sources.
    .OUTPUTS
        System.Management.Automation.CommandInfo
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.CommandInfo])]
    param(
        [Parameter(Mandatory)][string]$Name
    )

    # $global:SetupCommandBindingOverrides lets a host that exercises the callbacks
    # supply deterministic command bodies when its own scope cannot shadow them.
    $bindingOverrides = Get-Variable -Name 'SetupCommandBindingOverrides' -Scope Global -ErrorAction SilentlyContinue
    if ($null -ne $bindingOverrides -and $bindingOverrides.Value.ContainsKey($Name)) {
        return $bindingOverrides.Value[$Name]
    }

    $globalCommand = Get-Item -Path "Function:\global:$Name" -ErrorAction SilentlyContinue
    if ($null -ne $globalCommand) {
        return $globalCommand
    }

    return Get-Command -Name $Name -CommandType Function -ErrorAction Stop
}

function Get-SetupWizardSubItemMarker {
    # Keeps nested console rows visually distinct: branches use a tree branch,
    # environments use a target marker, add actions use a plus and everything else
    # falls back to the generic dash prefix.
    param(
        [Parameter(Mandatory)]$SubItem
    )

    $target = if ($null -ne $SubItem.PSObject.Properties['Target']) { $SubItem.Target } else { $null }
    $targetKind = if ($null -ne $target -and $null -ne $target.PSObject.Properties['Kind']) { [string]$target.Kind } else { '' }
    switch ($targetKind) {
        'Branch' { return '├' }
        'DevEnvironment' { return '>' }
        'BuildValidation' { return '>' }
        'DeploymentEnvironment' { return '>' }
    }

    if ($null -ne $SubItem.PSObject.Properties['Icon'] -and [string]$SubItem.Icon -eq 'plus') {
        return '+'
    }

    return '-'
}

function Invoke-SetupWizard {
    <#
    .SYNOPSIS
        Executes named setup steps linearly or through a guided navigation menu.
    .PARAMETER Steps
        Ordered objects with Name and Action scriptblock properties. Optional
        IsComplete and IsLocked properties represent completed prerequisite steps and may
        be scriptblocks evaluated when wizard state is refreshed;
        LockAfterCompletion prevents repeating one-time setup actions. Summary may
        be a string or scriptblock; scriptblocks are evaluated each time the menu is
        rendered. WebMenuAction moves a step from the browser step cards to an action
        above the cards; it remains a normal step in console setup.
        WebMenuActionDisabledReason provides the explanation shown when that action is
        unavailable. SubItems may be a scriptblock returning ordered objects with
        Label, Depth, and Target properties. These rows appear indented beneath their parent
        with a leading marker: a branch glyph for branches, a target glyph for
        environments, a plus for add actions and a dash otherwise. Top-level steps
        render in bright white; depth 1 branches use magenta, while deeper environment
        rows keep the standard menu color. Selecting one passes Target as the Action's
        first argument.
        Steps may provide
        HelpDocRelativePath and HelpRef to select their own help page and documentation
        revision. InputSignature may be a scriptblock or value identifying the inputs a
        completed step depends on; when an earlier step changes, later completed steps
        with an unchanged signature remain complete. Steps without a summary show
        Complete or Not configured.
    .PARAMETER PreviewAction
        Adds a preview action separate from required setup steps. It is available
        only after every setup step is complete and selecting it does not change setup
        completion. RequirePreview makes it mandatory before Apply.
    .PARAMETER PreviewActionName
        Label for the optional preview action.
    .PARAMETER RequirePreview
        Requires a successfully completed preview before Apply. Re-running any setup
        step invalidates that preview.
    .PARAMETER ApplyAction
        When supplied, adds an Apply changes action in a separate menu group. It is
        ready only after all setup steps are complete. Failed applies are reported and
        return to the menu without discarding step state.
    .PARAMETER CancelActionName
        Adds an always-available action that returns null without completing a step.
        Use it for optional nested editors that need an explicit decline.
    .PARAMETER PreApplyAction
        Optional callback invoked immediately before ApplyAction, after the wizard
        context switches to the apply step. Use it to reconcile resources that setup
        must not change while the user is still reviewing the preview. A failure is
        reported like an apply failure and returns to the menu; a preview never runs it.
    .PARAMETER ConfirmApplyAction
        Optional callback that must return true to continue with Apply. It runs after
        the readiness checks and immediately before PreApplyAction.
    .PARAMETER IsNewRepository
        Restricts new repositories to the furthest step reached, while still allowing
        users to revisit earlier steps.
    .PARAMETER RequireSequentialSteps
        Restricts navigation to the furthest step reached for workflows that must
        complete prerequisite steps in order. Later steps are dimmed; selecting one
        keeps the menu open and displays a reminder to complete earlier steps.
    .PARAMETER ReturnToCaller
        Requires ApplyAction, hides the whole-setup exit action, and returns null when
        the navigation menu is cancelled. Use this for nested editors.
    .PARAMETER HelpDocRelativePath
        Default help page for the wizard and steps without a step-specific page.
    .PARAMETER HelpRef
        Documentation revision used for wizard help links unless a prompt supplies
        another ref. F1 opens the current help page and resumes the prompt.
    .DESCRIPTION
        Without ApplyAction, a back marker repeats the preceding step; if the first
        step has no predecessor, setup is cancelled. With ApplyAction, step selection
        is menu-driven and all setup steps must complete before previewing or applying.
        PreviewAction does not change setup completion; RequirePreview makes a
        successful preview mandatory before Apply. Setup and action choices are
        grouped separately in the menu. Exit without applying changes is
        always available with ApplyAction and asks for confirmation before leaving.
        PreApplyAction runs only after the user chooses Apply, so reconciliation that
        depends on the final selection is deferred until then. Escape in a step returns
        to the navigation menu; Escape on that menu cancels
        setup. F1 opens the active help page without leaving the prompt. Re-running a
        step invalidates completion of later steps; locked prerequisite steps remain
        complete. Selecting an unavailable step or not-ready action keeps the menu open
        and displays guidance about its prerequisite or lock. No action side effects are
        rolled back.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Title,
        [Parameter(Mandatory)][array]$Steps,
        [Parameter()][scriptblock]$PreviewAction,
        [Parameter()][string]$PreviewActionName = 'Preview changes',
        [Parameter()][scriptblock]$ApplyAction,
        [Parameter()][string]$ApplyActionName = 'Apply changes',
        [Parameter()][string]$CancelActionName,
        [Parameter()][switch]$RequirePreview,
        [Parameter()][scriptblock]$ConfirmApplyAction,
        [Parameter()][scriptblock]$PreApplyAction,
        [Parameter()][switch]$IsNewRepository,
        [Parameter()][switch]$RequireSequentialSteps,
        [Parameter()][switch]$ReturnToCaller,
        [Parameter()][string]$HelpDocRelativePath,
        [Parameter()][string]$HelpRef
    )

    if ($PreviewAction -and -not $ApplyAction) {
        throw 'PreviewAction requires ApplyAction.'
    }
    if ($RequirePreview -and -not $PreviewAction) {
        throw 'RequirePreview requires PreviewAction.'
    }
    if ($ReturnToCaller -and -not $ApplyAction) {
        throw 'ReturnToCaller requires ApplyAction.'
    }

    if ($Steps.Count -eq 0 -and -not $ApplyAction) {
        return
    }

    $stepNames = @($Steps | ForEach-Object { [string]$_.Name })

    if ($ApplyAction) {
        Set-SetupReviewOutcomePlan -ActionPlan $null
        $previewActionIndex = -1
        $cancelActionIndex = -1
        $exitActionName = 'Exit without applying changes'
        $menuStepNames = @($stepNames)
        if ($PreviewAction) {
            $previewActionIndex = $menuStepNames.Count
            $menuStepNames += $PreviewActionName
        }
        $applyActionIndex = $menuStepNames.Count
        $menuStepNames += $ApplyActionName
        if (-not [string]::IsNullOrWhiteSpace($CancelActionName)) {
            $cancelActionIndex = $menuStepNames.Count
            $menuStepNames += $CancelActionName
        }
        $exitActionIndex = -1
        if (-not $ReturnToCaller) {
            $exitActionIndex = $menuStepNames.Count
            $menuStepNames += $exitActionName
        }
        $completedSteps = [bool[]]::new($Steps.Count)
        $lockedSteps = [bool[]]::new($Steps.Count)
        $completedStepSignatures = [object[]]::new($Steps.Count)
        $previewCompleted = $false
        for ($stepIndex = 0; $stepIndex -lt $Steps.Count; $stepIndex++) {
            $lockedSteps[$stepIndex] = Get-SetupWizardStepBooleanValue -Step $Steps[$stepIndex] -PropertyName 'IsLocked'
            $completedSteps[$stepIndex] = (
                $lockedSteps[$stepIndex] -or
                (Get-SetupWizardStepBooleanValue -Step $Steps[$stepIndex] -PropertyName 'IsComplete')
            )
            if ($completedSteps[$stepIndex]) {
                $completedStepSignatures[$stepIndex] = Get-SetupWizardStepInputSignature -Step $Steps[$stepIndex]
            }
        }
        $furthestStepIndex = -1
        while (($furthestStepIndex + 1) -lt $Steps.Count) {
            $nextIndex = $furthestStepIndex + 1
            $nextProperties = @($Steps[$nextIndex].PSObject.Properties.Name)
            if ($completedSteps[$nextIndex] -or ($nextProperties -contains 'IsOptional' -and [bool]$Steps[$nextIndex].IsOptional)) {
                $furthestStepIndex++
                continue
            }
            break
        }
        $requireSequentialSteps = $IsNewRepository -or $RequireSequentialSteps
        $currentStepIndex = 0
        $promptNotice = $null

        try {
            while ($true) {
                Sync-SetupWizardStepState `
                    -Steps $Steps `
                    -CompletedSteps $completedSteps `
                    -LockedSteps $lockedSteps `
                    -CompletedStepSignatures $completedStepSignatures
                $furthestStepIndex = -1
                while (($furthestStepIndex + 1) -lt $Steps.Count) {
                    $nextIndex = $furthestStepIndex + 1
                    $nextProperties = @($Steps[$nextIndex].PSObject.Properties.Name)
                    if ($completedSteps[$nextIndex] -or ($nextProperties -contains 'IsOptional' -and [bool]$Steps[$nextIndex].IsOptional)) {
                        $furthestStepIndex++
                        continue
                    }
                    break
                }

                $stepMenuItems = @()
                $stepMenuIndexes = @()
                $stepMenuTargets = @()
                $warningNotices = @()
                $dimMenuItems = @()
                $subItemStyles = @{}
                $hasSubItems = $false
                for ($stepIndex = 0; $stepIndex -lt $Steps.Count; $stepIndex++) {
                    # Spectre's menu search re-parses escaped brackets when it highlights
                    # a match, so the status marker must not look like markup.
                    $stepProperties = @($Steps[$stepIndex].PSObject.Properties.Name)
                    $subItems = @()
                    if ($stepProperties -contains 'SubItems') {
                        $subItemsValue = $Steps[$stepIndex].SubItems
                        if ($subItemsValue -is [scriptblock]) {
                            $subItems = @(& $subItemsValue)
                        }
                        elseif ($null -ne $subItemsValue) {
                            $subItems = @($subItemsValue)
                        }
                    }

                    $summaryText = 'Not configured'
                    if ($stepProperties -contains 'Summary' -and $subItems.Count -eq 0) {
                        $summaryValue = $Steps[$stepIndex].Summary
                        if ($summaryValue -is [scriptblock]) {
                            $summaryValue = @(& $summaryValue) -join ', '
                        }
                        elseif ($summaryValue -is [array]) {
                            $summaryValue = $summaryValue -join ', '
                        }

                        if (-not [string]::IsNullOrWhiteSpace([string]$summaryValue)) {
                            $summaryText = [string]$summaryValue
                        }
                    }
                    elseif ($completedSteps[$stepIndex] -and $subItems.Count -eq 0) {
                        $summaryText = if ($stepProperties -contains 'IsOptional' -and [bool]$Steps[$stepIndex].IsOptional) { 'Configured' } else { 'Complete' }
                    }
                    $summaryText = ($summaryText -replace '\s+', ' ').Trim()
                    if ([string]::IsNullOrWhiteSpace($summaryText)) {
                        $summaryText = if ($completedSteps[$stepIndex]) { 'Complete' } else { 'Not configured' }
                    }

                    $warningTexts = @()
                    if ($stepProperties -contains 'Warning' -and $Steps[$stepIndex].Warning) {
                        $warningValue = $Steps[$stepIndex].Warning
                        if ($warningValue -is [scriptblock]) {
                            $warningValue = & $warningValue
                        }
                        $warningTexts = @(
                            foreach ($warningItem in @($warningValue)) {
                                $normalizedWarning = ([string]$warningItem -replace '\s+', ' ').Trim()
                                if (-not [string]::IsNullOrWhiteSpace($normalizedWarning)) {
                                    $normalizedWarning
                                }
                            }
                        )
                    }
                    $unavailableReason = Get-SetupWizardStepUnavailableReason -Step $Steps[$stepIndex]
                    $unavailableWarning = Get-SetupWizardStepUnavailableWarning -Step $Steps[$stepIndex]
                    if (-not [string]::IsNullOrWhiteSpace($unavailableWarning)) {
                        $warningTexts += $unavailableWarning
                    }
                    $warningText = $warningTexts -join ' '
                    if ($warningTexts.Count -gt 0) {
                        $warningNotices += @($warningTexts | ForEach-Object { "$($stepNames[$stepIndex]): $_" })
                    }
                    $isOptionalStep = $stepProperties -contains 'IsOptional' -and [bool]$Steps[$stepIndex].IsOptional
                    $statusLabel = if (-not [string]::IsNullOrWhiteSpace($warningText)) { '⚠' } elseif ($isOptionalStep) { '' } elseif ($completedSteps[$stepIndex]) { '✓' } else { '•' }
                    $statusPrefix = if ([string]::IsNullOrWhiteSpace($statusLabel)) { '' } else { "$statusLabel " }

                    $lockedAfterCompletion = (
                        $stepProperties -contains 'LockAfterCompletion' -and
                        [bool]$Steps[$stepIndex].LockAfterCompletion -and
                        $completedSteps[$stepIndex]
                    )
                    $isStepUnavailable = (
                        $lockedSteps[$stepIndex] -or
                        $lockedAfterCompletion -or
                        -not [string]::IsNullOrWhiteSpace($unavailableReason) -or
                        ($requireSequentialSteps -and $stepIndex -gt ($furthestStepIndex + 1))
                    )
                    $stepMenuTitle = [string]$stepNames[$stepIndex]
                    if (-not [string]::IsNullOrWhiteSpace($warningText)) {
                        $stepMenuTitle += " - $warningText"
                    }
                    if (-not [string]::IsNullOrWhiteSpace($unavailableReason)) {
                        $stepMenuTitle += ' - Unavailable'
                    }
                    $stepMenuItem = if ($subItems.Count -gt 0) {
                        "$statusPrefix$stepMenuTitle"
                    }
                    else {
                        "$statusPrefix$stepMenuTitle - $summaryText"
                    }
                    $stepMenuItems += $stepMenuItem
                    if (-not [string]::IsNullOrWhiteSpace($warningText)) {
                        $subItemStyles[$stepMenuItem] = 'yellow'
                    }
                    else {
                        $subItemStyles[$stepMenuItem] = 'white'
                    }
                    if ($isStepUnavailable) {
                        $dimMenuItems += $stepMenuItem
                    }
                    $stepMenuIndexes += $stepIndex
                    $stepMenuTargets += [pscustomobject]@{
                        HasTarget = $false
                        Target    = $null
                    }

                    foreach ($subItem in $subItems) {
                        if ($null -eq $subItem) {
                            throw "Setup step '$($stepNames[$stepIndex])' returned a null SubItems entry."
                        }

                        $subItemProperties = @($subItem.PSObject.Properties.Name)
                        if (
                            $subItemProperties -notcontains 'Label' -or
                            $subItemProperties -notcontains 'Depth' -or
                            $subItemProperties -notcontains 'Target'
                        ) {
                            throw "Setup step '$($stepNames[$stepIndex])' SubItems must have Label, Depth, and Target properties."
                        }

                        $subItemLabel = [string]$subItem.Label
                        $subItemDepth = [int]$subItem.Depth
                        if ([string]::IsNullOrWhiteSpace($subItemLabel) -or $subItemDepth -lt 1 -or $null -eq $subItem.Target) {
                            throw "Setup step '$($stepNames[$stepIndex])' returned an invalid SubItems entry."
                        }

                        $subItemMarker = Get-SetupWizardSubItemMarker -SubItem $subItem
                        $subItemMenuText = ('  ' * $subItemDepth) + "$subItemMarker $subItemLabel"
                        $stepMenuItems += $subItemMenuText
                        # Top-level steps are bright white, so the first nested level
                        # uses magenta and deeper environment rows keep the terminal
                        # default to preserve the visual hierarchy.
                        if ($subItemDepth -eq 1) {
                            $subItemStyles[$subItemMenuText] = 'magenta'
                        }
                        if ($isStepUnavailable) {
                            $dimMenuItems += $subItemMenuText
                        }
                        $stepMenuIndexes += $stepIndex
                        $stepMenuTargets += [pscustomobject]@{
                            HasTarget = $true
                            Target    = $subItem.Target
                        }
                        $hasSubItems = $true
                    }
                }

                $requiredStepIndexes = @(
                    for ($requiredIndex = 0; $requiredIndex -lt $Steps.Count; $requiredIndex++) {
                        $requiredProperties = @($Steps[$requiredIndex].PSObject.Properties.Name)
                        if ($requiredProperties -notcontains 'IsOptional' -or -not [bool]$Steps[$requiredIndex].IsOptional) {
                            $requiredIndex
                        }
                    }
                )
                $allStepsCompleted = @($requiredStepIndexes | Where-Object { -not $completedSteps[$_] }).Count -eq 0
                $applyReady = $allStepsCompleted -and (-not $RequirePreview -or $previewCompleted)
                $applyMenuLabel = if ($applyReady) {
                    "$ApplyActionName - Ready"
                }
                elseif ($allStepsCompleted -and $RequirePreview) {
                    "$ApplyActionName (preview changes first) - Not ready"
                }
                else {
                    "$ApplyActionName (finish all setup steps first) - Not ready"
                }
                $previewMenuLabel = if ($allStepsCompleted) {
                    $PreviewActionName
                }
                else {
                    "$PreviewActionName (finish all setup steps first) - Not ready"
                }
                $actionMenuItems = @()
                if ($PreviewAction) {
                    $actionMenuItems += $previewMenuLabel
                }
                $actionMenuItems += $applyMenuLabel
                if ($cancelActionIndex -ge 0) {
                    $actionMenuItems += $CancelActionName
                }
                if (-not $ReturnToCaller) {
                    $actionMenuItems += $exitActionName
                }
                $nextStepIndex = -1
                for ($candidateStepIndex = 0; $candidateStepIndex -lt $Steps.Count; $candidateStepIndex++) {
                    $candidateProperties = @($Steps[$candidateStepIndex].PSObject.Properties.Name)
                    if (-not $completedSteps[$candidateStepIndex] -and
                        ($candidateProperties -notcontains 'IsOptional' -or -not [bool]$Steps[$candidateStepIndex].IsOptional)) {
                        $nextStepIndex = $candidateStepIndex
                        break
                    }
                }
                if ($allStepsCompleted) {
                    $menuItems = @($applyMenuLabel)
                    $menuStepIndexes = @($applyActionIndex)
                    $menuActionTargets = @([pscustomobject]@{ HasTarget = $false; Target = $null })
                    if ($PreviewAction) {
                        $menuItems += $previewMenuLabel
                        $menuStepIndexes += $previewActionIndex
                        $menuActionTargets += [pscustomobject]@{ HasTarget = $false; Target = $null }
                    }
                    if ($cancelActionIndex -ge 0) {
                        $menuItems += $CancelActionName
                        $menuStepIndexes += $cancelActionIndex
                        $menuActionTargets += [pscustomobject]@{ HasTarget = $false; Target = $null }
                    }
                    if (-not $ReturnToCaller) {
                        $menuItems += $exitActionName
                        $menuStepIndexes += $exitActionIndex
                        $menuActionTargets += [pscustomobject]@{ HasTarget = $false; Target = $null }
                    }
                    $menuItems += $stepMenuItems
                    $menuStepIndexes += $stepMenuIndexes
                    $menuActionTargets += $stepMenuTargets
                    $currentStepIndex = $applyActionIndex
                }
                else {
                    $menuItems = @($stepMenuItems)
                    $menuStepIndexes = @($stepMenuIndexes)
                    $menuActionTargets = @($stepMenuTargets)
                    if ($PreviewAction) {
                        $menuItems += $previewMenuLabel
                        $menuStepIndexes += $previewActionIndex
                        $menuActionTargets += [pscustomobject]@{ HasTarget = $false; Target = $null }
                    }
                    $menuItems += $applyMenuLabel
                    $menuStepIndexes += $applyActionIndex
                    $menuActionTargets += [pscustomobject]@{ HasTarget = $false; Target = $null }
                    if ($cancelActionIndex -ge 0) {
                        $menuItems += $CancelActionName
                        $menuStepIndexes += $cancelActionIndex
                        $menuActionTargets += [pscustomobject]@{ HasTarget = $false; Target = $null }
                    }
                    if (-not $ReturnToCaller) {
                        $menuItems += $exitActionName
                        $menuStepIndexes += $exitActionIndex
                        $menuActionTargets += [pscustomobject]@{ HasTarget = $false; Target = $null }
                    }
                    $currentStepIndex = $nextStepIndex
                }

                Set-SetupWizardContext `
                    -Title $Title `
                    -StepNames $menuStepNames `
                    -CurrentStepIndex $currentStepIndex `
                    -IsNavigationMenu `
                    -HelpDocRelativePath $HelpDocRelativePath `
                    -HelpRef $HelpRef

                $promptGuidanceLines = @(
                    'Work through each setup step, or select any available step to revisit it.'
                )
                if ($hasSubItems) {
                    $promptGuidanceLines += 'Select an indented branch or environment to jump to its configuration.'
                }
                if ($PreviewAction) {
                    if ($RequirePreview) {
                        $promptGuidanceLines += "Complete $PreviewActionName successfully before applying. Re-running any setup step requires a new preview."
                    }
                    else {
                        $promptGuidanceLines += "$PreviewActionName is available after every setup step is complete and does not complete a setup step."
                    }
                }
                $promptGuidanceLines += if ($RequirePreview) {
                    "$ApplyActionName is available after every setup step has been completed and the current selections have been previewed."
                }
                else {
                    "$ApplyActionName is available after every setup step has been completed."
                }
                if ($cancelActionIndex -ge 0) {
                    $promptGuidanceLines += "Choose $CancelActionName to return without completing this configuration."
                }
                if (-not $ReturnToCaller) {
                    $promptGuidanceLines += "$exitActionName asks for confirmation before ending setup without applying the pending changes."
                }
                $promptGuidanceLines = @($warningNotices | ForEach-Object { "Warning: $_" }) + $promptGuidanceLines
                if ($nextStepIndex -ge 0) {
                    $nextProperties = @($Steps[$nextStepIndex].PSObject.Properties.Name)
                    $nextHelp = if ($nextProperties -contains 'Help' -and $Steps[$nextStepIndex].Help) { $Steps[$nextStepIndex].Help } else { Get-SetupStepHelpText -Name ([string]$Steps[$nextStepIndex].Name) }
                    if ($nextHelp) {
                        if ($nextHelp -is [scriptblock]) { $nextHelp = & $nextHelp }
                        $promptGuidanceLines = @("Next - $($stepNames[$nextStepIndex]): $(([string]$nextHelp -replace '\s+', ' ').Trim())") + $promptGuidanceLines
                    }
                }
                $introduction = Get-SetupWizardIntroduction -HelpDocRelativePath $HelpDocRelativePath
                if (-not [string]::IsNullOrWhiteSpace($introduction)) {
                    $promptGuidanceLines = @("First time here? $introduction Press F1 for the quickstart.") + $promptGuidanceLines
                }
                if (-not [string]::IsNullOrWhiteSpace($promptNotice)) {
                    $promptGuidanceLines = @($promptNotice) + $promptGuidanceLines
                }

                $selection = Select-FromMenu `
                    -Title "$Title menu" `
                    -Items $menuItems `
                    -DimItems $dimMenuItems `
                    -ItemStyles $subItemStyles `
                    -ActionItems $actionMenuItems `
                    -ActionSectionTitle '---' `
                    -ActionSectionFirst:$allStepsCompleted `
                    -PromptGuidanceLines $promptGuidanceLines
                $promptNotice = $null

                if ($null -eq $selection) {
                    if ($ReturnToCaller) {
                        return $null
                    }
                    Set-SetupReviewOutcomeFallback -Steps $Steps -CompletedSteps $completedSteps
                    throw 'Setup cancelled before changes were applied.'
                }

                $selectedStepIndex = $menuStepIndexes[$selection]
                $selectedMenuTarget = $menuActionTargets[$selection]
                if ($selectedStepIndex -eq $exitActionIndex) {
                    $currentStepIndex = $exitActionIndex
                    Set-SetupWizardContext `
                        -Title $Title `
                        -StepNames $menuStepNames `
                        -CurrentStepIndex $currentStepIndex `
                        -HelpDocRelativePath $HelpDocRelativePath `
                        -HelpRef $HelpRef
                    try {
                        $exitWithoutApplying = Read-YesNo `
                            -Prompt 'Exit setup without applying changes?' `
                            -PromptGuidanceLines @(
                                'Your current setup selections will not be applied.',
                                'Resources created during earlier setup prerequisites are not rolled back.'
                            ) `
                            -DefaultNo
                    }
                    catch {
                        if (Test-IsSetupWizardBackException -Exception $_.Exception) {
                            continue
                        }
                        throw
                    }

                    if ($exitWithoutApplying) {
                        Write-Host 'Exiting setup without applying changes.' -ForegroundColor Yellow
                        Set-SetupReviewOutcomeFallback -Steps $Steps -CompletedSteps $completedSteps
                        throw 'Setup exited without applying changes.'
                    }

                    continue
                }

                if ($selectedStepIndex -eq $cancelActionIndex) {
                    return $null
                }

                if ($selectedStepIndex -eq $applyActionIndex) {
                    if (-not $allStepsCompleted) {
                        $promptNotice = 'Complete every setup step before applying changes.'
                        continue
                    }
                    if ($RequirePreview -and -not $previewCompleted) {
                        $promptNotice = "Successfully complete $PreviewActionName for the current selections before applying changes."
                        continue
                    }

                    $confirmApplyWarningCommand = Get-SetupCommandBinding -Name Confirm-SetupWizardApplyWarning
                    if (-not (& $confirmApplyWarningCommand -Warning $warningNotices -ApplyActionName $ApplyActionName)) {
                        continue
                    }

                    $applyAttempted = $false
                    try {
                        $currentStepIndex = $applyActionIndex
                        Set-SetupWizardContext `
                            -Title $Title `
                            -StepNames $menuStepNames `
                            -CurrentStepIndex $applyActionIndex `
                            -HelpDocRelativePath $HelpDocRelativePath `
                            -HelpRef $HelpRef
                        if ($ConfirmApplyAction -and -not (& $ConfirmApplyAction)) {
                            $promptNotice = 'Apply was cancelled. Review the plan before applying changes.'
                            continue
                        }
                        $applyAttempted = $true
                        if ($PreApplyAction) {
                            & $PreApplyAction
                        }
                        $applyResult = & $ApplyAction
                        Set-SetupReviewOutcomeState -State 'Succeeded'
                        return $applyResult
                    }
                    catch {
                        if (Test-IsSetupWizardBackException -Exception $_.Exception) {
                            continue
                        }
                        if (Test-IsUserInterruptException -Exception $_.Exception) {
                            if ($applyAttempted) {
                                Set-SetupReviewOutcomeState -State 'Failed' -FailureMessage $_.Exception.Message
                            }
                            throw
                        }

                        if ($applyAttempted) {
                            Set-SetupReviewOutcomeState -State 'Failed' -FailureMessage $_.Exception.Message
                        }
                        Write-SetupWizardApplyFailure -OperationName $ApplyActionName -ErrorRecord $_
                        continue
                    }
                }

                if ($selectedStepIndex -eq $previewActionIndex) {
                    if (-not $allStepsCompleted) {
                        $promptNotice = 'Complete every setup step before previewing changes.'
                        continue
                    }

                    $currentStepIndex = $previewActionIndex
                    Set-SetupWizardContext `
                        -Title $Title `
                        -StepNames $menuStepNames `
                        -CurrentStepIndex $currentStepIndex `
                        -HelpDocRelativePath $HelpDocRelativePath `
                        -HelpRef $HelpRef
                    try {
                        $previewResult = & $PreviewAction
                        if ($previewResult -is [bool] -and -not $previewResult) {
                            $previewCompleted = $false
                            $promptNotice = 'The preview did not complete successfully. Resolve the reported issue and preview again.'
                        }
                        else {
                            $previewCompleted = $true
                        }
                    }
                    catch {
                        if (Test-IsSetupWizardBackException -Exception $_.Exception) {
                            continue
                        }
                        throw
                    }
                    continue
                }

                $selectedStepProperties = @($Steps[$selectedStepIndex].PSObject.Properties.Name)
                $selectedUnavailableReason = Get-SetupWizardStepUnavailableReason -Step $Steps[$selectedStepIndex]
                if (-not [string]::IsNullOrWhiteSpace($selectedUnavailableReason)) {
                    $selectedUnavailableWarning = Get-SetupWizardStepUnavailableWarning -Step $Steps[$selectedStepIndex]
                    $promptNotice = if ([string]::IsNullOrWhiteSpace($selectedUnavailableWarning)) { $selectedUnavailableReason } else { "$selectedUnavailableReason $selectedUnavailableWarning" }
                    continue
                }
                $lockedAfterCompletion = (
                    $selectedStepProperties -contains 'LockAfterCompletion' -and
                    [bool]$Steps[$selectedStepIndex].LockAfterCompletion -and
                    $completedSteps[$selectedStepIndex]
                )
                if ($lockedSteps[$selectedStepIndex] -or $lockedAfterCompletion) {
                    $promptNotice = 'This setup step is locked because it has already been completed.'
                    continue
                }

                if ($requireSequentialSteps -and $selectedStepIndex -gt ($furthestStepIndex + 1)) {
                    $promptNotice = 'Complete the earlier setup steps before moving forward.'
                    continue
                }

                $currentStepIndex = $selectedStepIndex
                $stepHelpDocRelativePath = $HelpDocRelativePath
                $stepHelpRef = $HelpRef
                if (
                    $selectedStepProperties -contains 'HelpDocRelativePath' -and
                    -not [string]::IsNullOrWhiteSpace([string]$Steps[$selectedStepIndex].HelpDocRelativePath)
                ) {
                    $stepHelpDocRelativePath = [string]$Steps[$selectedStepIndex].HelpDocRelativePath
                }
                if (
                    $selectedStepProperties -contains 'HelpRef' -and
                    -not [string]::IsNullOrWhiteSpace([string]$Steps[$selectedStepIndex].HelpRef)
                ) {
                    $stepHelpRef = [string]$Steps[$selectedStepIndex].HelpRef
                }
                Set-SetupWizardContext `
                    -Title $Title `
                    -StepNames $menuStepNames `
                    -CurrentStepIndex $currentStepIndex `
                    -HelpDocRelativePath $stepHelpDocRelativePath `
                    -HelpRef $stepHelpRef
                try {
                    $previewCompleted = $false
                    Set-SetupReviewOutcomePlan -ActionPlan $null
                    if ($selectedMenuTarget.HasTarget) {
                        & $Steps[$selectedStepIndex].Action $selectedMenuTarget.Target | Out-Null
                    }
                    else {
                        & $Steps[$selectedStepIndex].Action | Out-Null
                    }
                }
                catch {
                    if (Test-IsSetupWizardBackException -Exception $_.Exception) {
                        continue
                    }
                    if (Test-IsSetupWizardCancelException -Exception $_.Exception) {
                        return $null
                    }
                    throw
                }

                $completedSteps[$selectedStepIndex] = $true
                $completedStepSignatures[$selectedStepIndex] = Get-SetupWizardStepInputSignature -Step $Steps[$selectedStepIndex]
                Sync-SetupWizardStepState `
                    -Steps $Steps `
                    -CompletedSteps $completedSteps `
                    -LockedSteps $lockedSteps `
                    -CompletedStepSignatures $completedStepSignatures
                for ($laterStepIndex = $selectedStepIndex + 1; $laterStepIndex -lt $Steps.Count; $laterStepIndex++) {
                    if ($lockedSteps[$laterStepIndex]) {
                        continue
                    }

                    # A completed step with an unchanged input signature is independent
                    # of the edited step, so retain it. Steps without a signature keep the
                    # conservative invalidate-everything-after behavior.
                    $laterStepProperties = @($Steps[$laterStepIndex].PSObject.Properties.Name)
                    if ($laterStepProperties -contains 'IsOptional' -and [bool]$Steps[$laterStepIndex].IsOptional) {
                        continue
                    }
                    if ($laterStepProperties -contains 'InputSignature' -and $completedSteps[$laterStepIndex]) {
                        $currentSignature = Get-SetupWizardStepInputSignature -Step $Steps[$laterStepIndex]
                        if ($currentSignature -ceq [string]$completedStepSignatures[$laterStepIndex]) {
                            continue
                        }
                    }

                    $completedSteps[$laterStepIndex] = $false
                    $completedStepSignatures[$laterStepIndex] = $null
                }

                # Auto-completed and locked steps count toward sequential progress even
                # when the user never selects them, so the next editable step stays reachable.
                $furthestStepIndex = -1
                while (($furthestStepIndex + 1) -lt $Steps.Count) {
                    $nextIndex = $furthestStepIndex + 1
                    $nextProperties = @($Steps[$nextIndex].PSObject.Properties.Name)
                    if ($completedSteps[$nextIndex] -or ($nextProperties -contains 'IsOptional' -and [bool]$Steps[$nextIndex].IsOptional)) {
                        $furthestStepIndex++
                        continue
                    }
                    break
                }
            }
        }
        finally {
            Clear-SetupWizardContext
        }
    }

    $currentStepIndex = 0
    try {
        while ($currentStepIndex -lt $Steps.Count) {
            try {
                $stepProperties = @($Steps[$currentStepIndex].PSObject.Properties.Name)
                $stepHelpDocRelativePath = $HelpDocRelativePath
                $stepHelpRef = $HelpRef
                if (
                    $stepProperties -contains 'HelpDocRelativePath' -and
                    -not [string]::IsNullOrWhiteSpace([string]$Steps[$currentStepIndex].HelpDocRelativePath)
                ) {
                    $stepHelpDocRelativePath = [string]$Steps[$currentStepIndex].HelpDocRelativePath
                }
                if (
                    $stepProperties -contains 'HelpRef' -and
                    -not [string]::IsNullOrWhiteSpace([string]$Steps[$currentStepIndex].HelpRef)
                ) {
                    $stepHelpRef = [string]$Steps[$currentStepIndex].HelpRef
                }
                Set-SetupWizardContext `
                    -Title $Title `
                    -StepNames $stepNames `
                    -CurrentStepIndex $currentStepIndex `
                    -HelpDocRelativePath $stepHelpDocRelativePath `
                    -HelpRef $stepHelpRef
                & $Steps[$currentStepIndex].Action
                $currentStepIndex++
            }
            catch {
                if (Test-IsSetupWizardBackException -Exception $_.Exception) {
                    if ($currentStepIndex -gt 0) {
                        $currentStepIndex--
                        continue
                    }

                    throw ([System.OperationCanceledException]::new('Setup cancelled by user.'))
                }
                if (Test-IsSetupWizardCancelException -Exception $_.Exception) {
                    return $null
                }

                throw
            }
        }
    }
    finally {
        Clear-SetupWizardContext
    }
}

function Confirm-SetupWizardApplyWarning {
    # Shows outstanding step warnings before apply; returns $true to continue, $false to go back.
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter()][AllowEmptyCollection()][string[]]$Warning = @(),
        [Parameter(Mandatory)][string]$ApplyActionName
    )

    if (@($Warning).Count -eq 0) { return $true }

    $choice = Select-FromMenu `
        -Title 'Warnings to review before applying' `
        -Items @('Go back and review', "Continue with $ApplyActionName anyway") `
        -PromptGuidanceLines (@($Warning | ForEach-Object { "Warning: $_" }))
    return ($choice -eq 1)
}

function Confirm-SetupApplyPlan {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$ProviderName,
        [Parameter(Mandatory)][string]$TargetName,
        [Parameter()][AllowEmptyString()][string]$TenantId,
        [Parameter()][AllowEmptyCollection()][object[]]$EnvironmentConfigurations = @(),
        [Parameter()][AllowEmptyCollection()][object[]]$FileChanges = @(),
        [Parameter()][AllowEmptyCollection()][object[]]$ResourceChanges = @(),
        [Parameter()][AllowNull()][object]$PublicationTarget
    )

    $actionPlan = Get-SetupReviewActionPlan `
        -FileChanges $FileChanges `
        -ResourceChanges $ResourceChanges `
        -PublicationTarget $PublicationTarget
    $actionUnit = if ($actionPlan.ActionCount -eq 1) { 'action' } else { 'actions' }
    $tenantName = if ([string]::IsNullOrWhiteSpace($TenantId)) { '<not applicable>' } else { $TenantId }
    $optionalNotes = @()
    if ($actionPlan.OptionalActionCount -gt 0) {
        $optionalActionCount = $actionPlan.OptionalActionCount
        $optionalActionGuidance = if ($optionalActionCount -eq 1) {
            "$optionalActionCount optional action is listed in Preview and requires separate confirmation."
        }
        else {
            "$optionalActionCount optional actions are listed in Preview and require separate confirmation."
        }
        $optionalNotes += $optionalActionGuidance
    }
    $unassessedDataverseCount = [int]$actionPlan.UnassessedDataverseAccessCount
    if ($unassessedDataverseCount -gt 0) {
        $unassessedTargets = @($actionPlan.UnassessedDataverseAccessTargets) -join '; '
        $environmentLabel = if ($unassessedDataverseCount -eq 1) {
            '1 environment'
        }
        else {
            "$unassessedDataverseCount environments"
        }
        $optionalNotes += "Preview could not assess Dataverse user and role changes for $environmentLabel ($unassessedTargets). Apply will still attempt those writes, which are not included in the reviewed action count."
    }

    $seenEnvironmentUrls = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $environmentNames = [System.Collections.Generic.List[string]]::new()
    foreach ($environment in $EnvironmentConfigurations) {
        $shortName = [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'ShortName')
        $url = [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'Url')
        $identity = if ([string]::IsNullOrWhiteSpace($url)) { $shortName } else { $url.TrimEnd('/') }
        if ([string]::IsNullOrWhiteSpace($identity) -or -not $seenEnvironmentUrls.Add($identity)) {
            continue
        }
        $environmentNames.Add("$shortName ($url)")
    }
    $environmentSummary = if ($environmentNames.Count -eq 0) { 'None' } else { $environmentNames -join '; ' }
    $context = [ordered]@{
        Provider                             = $ProviderName
        'Repository/project'                 = $TargetName
        'Entra tenant'                       = $tenantName
        'Affected Dataverse environments'    = $environmentSummary
    }
    $warnings = @(
        'Secret values are intentionally omitted.'
        'Setup can leave partial changes if it fails or is interrupted.'
        'You are responsible for being able to roll back any changes if needed; check your backups before proceeding.'
    )
    $applyPrompt = if ($actionPlan.ActionCount -eq 0 -and $unassessedDataverseCount -gt 0) {
        'Apply these 0 reviewed actions and attempt the unassessed Dataverse writes now?'
    }
    else {
        "Apply these $($actionPlan.ActionCount) reviewed $actionUnit now?"
    }
    $confirmed = Read-SetupApplyConfirmation `
        -Prompt $applyPrompt `
        -ActionPlan $actionPlan `
        -Context $context `
        -PlanNotes $optionalNotes `
        -Warnings $warnings

    return [pscustomobject]@{
        Confirmed                          = [bool]$confirmed
        ActionCount                        = [int]$actionPlan.ActionCount
        UnassessedDataverseAccessCount     = $unassessedDataverseCount
    }
}

function New-SetupRepositoryBackupBranch {
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$TargetBranch,
        [Parameter()][AllowEmptyString()][string]$AccessToken = ''
    )

    & git check-ref-format --branch $TargetBranch 2>$null | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw "Cannot create a repository backup because target branch '$TargetBranch' is invalid."
    }

    $branchSlug = ($TargetBranch -replace '[^A-Za-z0-9._-]+', '-').Trim('-')
    if ($branchSlug.Length -gt 48) {
        $branchSlug = $branchSlug.Substring(0, 48)
    }
    if ([string]::IsNullOrWhiteSpace($branchSlug)) {
        $branchSlug = 'target'
    }
    $backupBranch = "alm4dataverse-setup-backup/$branchSlug/$([DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ'))-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
    if (-not $PSCmdlet.ShouldProcess("$RepositoryRoot/$TargetBranch", "Create backup branch '$backupBranch' on origin")) {
        return
    }

    Push-Location $RepositoryRoot
    try {
        $gitConfigArguments = @()
        if (-not [string]::IsNullOrWhiteSpace($AccessToken)) {
            $gitConfigArguments = @('-c', "http.extraheader=AUTHORIZATION: bearer $AccessToken")
        }

        $trackingRef = "refs/remotes/origin/$TargetBranch"
        $fetchRefspec = "+refs/heads/$TargetBranch`:$trackingRef"
        $fetchOutput = @(& git @gitConfigArguments fetch --no-tags origin $fetchRefspec 2>&1)
        if ($LASTEXITCODE -ne 0) {
            $fetchDetails = ($fetchOutput | ForEach-Object { [string]$_ }) -join [Environment]::NewLine
            throw "Could not fetch target branch '$TargetBranch' to create a backup branch. No setup changes were published. $fetchDetails"
        }

        $targetCommit = (& git rev-parse --verify --quiet "$trackingRef^{commit}" 2>$null | Out-String).Trim()
        if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($targetCommit)) {
            throw "Target branch '$TargetBranch' has no commit to back up. No setup changes were published."
        }

        $backupRefspec = "$trackingRef`:refs/heads/$backupBranch"
        $pushOutput = @(& git @gitConfigArguments push origin $backupRefspec 2>&1)
        if ($LASTEXITCODE -ne 0) {
            $pushDetails = ($pushOutput | ForEach-Object { [string]$_ }) -join [Environment]::NewLine
            throw "Could not create backup branch '$backupBranch' on origin. No setup changes were published. $pushDetails"
        }

        Write-Host "Created repository backup branch '$backupBranch' at $targetCommit." -ForegroundColor Green
        return [pscustomobject]@{
            TargetBranch = $TargetBranch
            BackupBranch = $backupBranch
            Commit = $targetCommit
        }
    }
    finally {
        Pop-Location
    }
}

function Test-SetupRepositoryBackupAvailable {
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$TargetBranch,
        [Parameter()][AllowEmptyString()][string]$AccessToken = ''
    )

    & git check-ref-format --branch $TargetBranch 2>$null | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw "Cannot check backup availability because target branch '$TargetBranch' is invalid."
    }

    Push-Location $RepositoryRoot
    try {
        $gitConfigArguments = @()
        if (-not [string]::IsNullOrWhiteSpace($AccessToken)) {
            $gitConfigArguments = @('-c', "http.extraheader=AUTHORIZATION: bearer $AccessToken")
        }

        $output = @(& git @gitConfigArguments ls-remote --exit-code --heads origin "refs/heads/$TargetBranch" 2>&1)
        if ($LASTEXITCODE -eq 0) {
            return $true
        }
        if ($LASTEXITCODE -eq 2) {
            return $false
        }

        $details = ($output | ForEach-Object { [string]$_ }) -join [Environment]::NewLine
        throw "Could not check whether target branch '$TargetBranch' can be backed up. $details"
    }
    finally {
        Pop-Location
    }
}

function Get-SetupStepHelpText {
    <#
    .SYNOPSIS
        Returns the short plain-language help shown for a setup step.
    .DESCRIPTION
        One place for the wording so the GitHub flow, the Azure DevOps flow and the
        screenshot capture tool never drift apart. Returns an empty string for a step
        that has no help.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Name
    )

    $help = @{
        'Select cloud'                                     = 'The Microsoft cloud that hosts your environments. Keep Public cloud unless your organization uses a government or national cloud. Only the public cloud has been tested end to end.'
        'Select shared workflow repository'                = 'Where the shared ALM4Dataverse automation comes from. The public repository is simplest. Choose your own copy only if your organization must control when it changes.'
        'Select shared repository'                         = 'The repository in your project that holds the shared ALM4Dataverse automation. Your own app stays in a separate repository.'
        'Define shared repository update strategy'         = 'How your copy of the shared automation gets updates. Keep the suggestion unless your organization has changed its copy.'
        'Configure GitHub deployment strategy'             = 'How a build moves from test to production, and where GitHub stores sign-in details. Keep the suggestions for a first setup.'
        'Configure Dataverse requirement'                  = 'Keep Yes if your apps use Dataverse. Choose No only for a repository whose environments do not include it, such as one that deploys only CMR apps.'
        'Choose branches and environments'                 = 'Which development environment you export from, and where each build is deployed. For a first setup, use main with one development and one test environment.'
        'Configure solutions'                              = 'Which solutions to save in Git and deploy. Add at least one, and put a solution after any others that it depends on.'
        'Configure Dynamics 365 apps'                      = 'Optional. Dynamics 365 apps that every environment needs, and the lowest version of each. EXPORT records the DEV version when no minimum is pinned.'
        'Configure Solution Checker'                       = 'Optional. Run Microsoft''s Solution Checker during BUILD to find common problems in your solutions.'
        'Configure Copilot Managed Runtime apps'           = 'Optional, experimental. Deploy Copilot Managed Runtime (CMR) apps from the same build as your solutions.'
        'Configure environment settings'                   = 'Optional. Dataverse and Power Platform settings to keep the same everywhere, so nobody has to change them by hand.'
        'Configure environment value sources'              = 'Optional. Read variables from a file in the repository, or secrets from Azure Key Vault, instead of storing them in GitHub or Azure DevOps.'
        'Configure plug-ins, Code Apps and web resources'  = 'Optional. If your team writes code, BUILD can compile it from Git and put the result in your solution. Covers plug-ins, web resources, Code Apps and Power Pages code sites.'
        'Configure data'                                   = 'Optional. Records that must be the same in every environment, such as categories and other lookup values. This is not a backup, and the records can be read in Git.'
        'Configure assets and hooks'                       = 'Optional. Your own scripts (hooks) and extra files, for work that no other step covers.'
        'Configure SharePoint PnP templates'               = 'Optional. SharePoint lists, libraries and pages to deploy with your app. Applying a template can overwrite changes people made to the site.'
        'Configure Power BI and Fabric workspaces'         = 'Optional. Reports, semantic models and other Fabric items to deploy with your app. Data refresh is set up separately.'
        'Configure classic Power Pages sites'              = 'Optional. Power Pages sites to copy from development and upload to each environment, with settings for each one.'
        'Configure UI tests'                               = 'Optional. Test your app automatically in a real browser with Playwright. Needs dedicated test accounts, and somebody to maintain the tests.'
        'Configure deployment assurance'                   = 'Optional, preview. Check an environment before and after each deployment, or take a backup first.'
        'Advanced'                                         = 'Tool versions, speed, timeouts and other rarely needed settings. The defaults suit most teams.'
        'Choose publication method'                        = 'Whether setup saves its files straight to the branch or opens a pull request for somebody to review first.'
        'Preview changes'                                  = 'See every file and resource that setup would change. Preview itself changes nothing.'
    }
    if ($help.ContainsKey($Name)) { return [string]$help[$Name] }
    return ''
}

function Get-SetupHelpLinkLabel {
    <#
    .SYNOPSIS
        Names the documentation page that a setup help link opens.
    .DESCRIPTION
        Reads the page from a documentation-site or repository link. An unknown page
        gets a general label, so a fork can add its own pages.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowEmptyString()][string]$Url
    )

    $labels = @{
        'concepts/approvals-and-releases'         = 'Approvals and releases'
        'concepts/how-your-team-works'            = 'How your team works'
        'concepts/settings-and-connections'       = 'Settings and connections'
        'config/alm-config'                       = 'Settings reference'
        'config/azdo-environment-service-connection' = 'Azure DevOps service connections'
        'config/azdo-environment-variable-group'  = 'Azure DevOps variable groups'
        'config/configuration-warnings'           = 'Configuration warnings'
        'config/github-secrets'                   = 'GitHub variables and secrets'
        'config/gitlab-variables'                 = 'GitLab variables and secrets'
        'getting-started/prepare'                 = 'What you need before you start'
        'getting-started/quickstart-azdo'         = 'Azure DevOps quickstart'
        'getting-started/quickstart-github'       = 'GitHub quickstart'
        'setup/advanced-settings'                 = 'Advanced settings'
        'setup/apply-committed-config'            = 'Apply a committed configuration'
        'setup/authentication-options'            = 'Accounts and sign-in'
        'setup/automated-setup'                   = 'Setup guide'
        'setup/azdo-manual-setup'                 = 'Azure DevOps manual setup'
        'setup/azdo-organisation-requirements'    = 'Azure DevOps requirements'
        'setup/build-export-tuning'               = 'Build and export settings'
        'setup/classic-power-pages'               = 'Power Pages sites'
        'setup/component-mappings'                = 'Plug-ins, web resources and Code Apps'
        'setup/configuration-settings'            = 'Environment settings'
        'setup/d365-apps'                         = 'Dynamics 365 apps'
        'setup/dataverse-requirement'             = 'Dataverse requirement'
        'setup/dataverse-runtime-values'          = 'Connections and environment values'
        'setup/deployment-ordering'               = 'Deployment order'
        'setup/github-manual-setup'               = 'GitHub deployment settings'
        'setup/github-variables'                  = 'GitHub variables checklist'
        'setup/gitlab-manual-setup'               = 'GitLab CI manual setup'
        'setup/gitlab-variables'                  = 'GitLab variables checklist'
        'setup/platform-limitations'              = 'Platform limits'
        'setup/runtime-dependencies'              = 'Tool versions'
        'setup/solutions-and-solution-checker'    = 'Solutions and Solution Checker'
        'setup/static-analysis'                   = 'Static analysis'
        'usage/adding-azure-resources'            = 'Azure resources'
        'usage/adding-ui-tests'                   = 'UI tests'
        'usage/branching-strategies'              = 'Branches'
        'usage/building-releases'                 = 'BUILD'
        'usage/copilot-managed-runtime-apps'      = 'Copilot Managed Runtime apps'
        'usage/deploying'                         = 'DEPLOY'
        'usage/deployment-assurance'              = 'Deployment assurance'
        'usage/environment-analysis'              = 'Environment Analysis'
        'usage/environment-value-sources'         = 'Where values are stored'
        'usage/exporting-changes'                 = 'EXPORT'
        'usage/importing-changes'                 = 'IMPORT'
        'usage/powerbi-fabric'                    = 'Power BI and Fabric workspaces'
        'usage/security-assignments'              = 'Security assignments'
        'usage/shared-repository'                 = 'Your shared repository'
        'usage/sharepoint-pnp-templates'          = 'SharePoint templates'
        'usage/updating'                          = 'Updating ALM4Dataverse'
        'usage/versioning-configuration-data'     = 'Configuration data'
        'usage/writing-hooks'                     = 'Hooks and assets'
    }
    if ($Url -match '/(?<page>(?:concepts|config|getting-started|setup|usage)/[a-z0-9-]+)(?:\.md|/)?(?:#.*)?$' -and $labels.ContainsKey($Matches.page)) {
        return "Learn more: $($labels[$Matches.page])"
    }
    return 'Learn more in the documentation'
}

function Get-SetupMainHelpDocPath {
    <#
    .SYNOPSIS
        Chooses the guide for the setup map: the quickstart for a new repository, or
        the explanation of each step when setup is run again.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][ValidateSet('github', 'azdo')][string]$Platform
    )

    $isExisting = Get-Variable -Name 'existingSetupMode' -Scope Script -ValueOnly -ErrorAction SilentlyContinue
    if ($null -ne $isExisting -and -not [bool]$isExisting) {
        return "docs/getting-started/quickstart-$Platform.md#2-answer-the-main-questions"
    }
    return 'docs/setup/automated-setup.md#guided-setup-steps'
}

function Get-SetupWizardIntroduction {
    <#
    .SYNOPSIS
        Returns the first-time advice shown above the setup map, or an empty string.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowEmptyString()][string]$HelpDocRelativePath
    )

    if ($HelpDocRelativePath -notmatch '/getting-started/quickstart-(?:github|azdo)\.md') { return '' }
    return 'Do each step shown as Next, then add your solutions. The optional steps can wait. Setup asks before it creates anything, and it changes your files only when you choose Apply changes.'
}

function Write-SetupWizardApplyFailure {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$OperationName,
        [Parameter(Mandatory)][System.Management.Automation.ErrorRecord]$ErrorRecord
    )

    Initialize-SpectreConsole
    $errorMessage = [string]$ErrorRecord.Exception.Message
    $errorType = [string]$ErrorRecord.Exception.GetType().Name
    [Spectre.Console.AnsiConsole]::MarkupLine("[bold red]$([string](ConvertTo-SpectreMarkupLiteral -Text "Apply failed: $OperationName"))[/]")
    [Spectre.Console.AnsiConsole]::MarkupLine("[yellow]$([string](ConvertTo-SpectreMarkupLiteral -Text $errorType)): $([string](ConvertTo-SpectreMarkupLiteral -Text $errorMessage))[/]")
    [Spectre.Console.AnsiConsole]::MarkupLine('[grey]Your setup selections are still available. Edit a step or select Apply changes to retry.[/]')

    if ($ErrorRecord.InvocationInfo.PositionMessage) {
        [Spectre.Console.AnsiConsole]::MarkupLine("[grey]$([string](ConvertTo-SpectreMarkupLiteral -Text $ErrorRecord.InvocationInfo.PositionMessage.Trim()))[/]")
    }
}

function Confirm-SetupReviewAction {
    # Returns no value when the action is selected; Back or Cancel throws.
    [CmdletBinding()]
    param(
        [Parameter()][string]$ApplyLabel = 'Apply changes',
        [Parameter()][string]$Title = 'Review complete. Apply the configuration?'
    )

    $selection = Select-FromMenu `
        -Title $Title `
        -Items @($ApplyLabel) `
        -ActionItems @($ApplyLabel) `
        -ActionSectionTitle '---' `
        -PromptGuidanceLines @('Are you ready to apply the changes?') `
        -PromptGuidanceDocRelativePath 'docs/setup/automated-setup.md#5-preview-and-apply'

    if ($null -eq $selection) {
        throw 'Setup cancelled by user.'
    }
}
