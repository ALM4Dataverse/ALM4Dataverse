<#
.SYNOPSIS
    Shared helpers for Dataverse environment-variable definition metadata and validation.
.DESCRIPTION
    Reads the Required, hint, Learn more URL and input control/validation settings
    that Dataverse stores on environmentvariabledefinition records and exports into
    environmentvariabledefinition.xml. Validation applies the rules locally with .NET
    regular expressions, matching the Dataverse plug-in engine as closely as the
    currently undocumented metadata allows. Unknown or malformed metadata is reported
    as Unassessable instead of guessed. Values are never included in messages.
#>

function Get-AlmEnvironmentVariableMetadataValue {
    <#
    .SYNOPSIS
        Reads a dictionary or object property by one of several case-insensitive names.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter()][AllowNull()][object]$InputObject,
        [Parameter(Mandatory)][string[]]$Name
    )

    if ($null -eq $InputObject) { return $null }
    if ($InputObject -is [System.Collections.IDictionary]) {
        foreach ($candidate in $Name) {
            foreach ($key in @($InputObject.Keys)) {
                if ([string]$key -ieq $candidate) { return $InputObject[$key] }
            }
        }
        return $null
    }
    foreach ($candidate in $Name) {
        $property = $InputObject.PSObject.Properties[$candidate]
        if ($null -ne $property -and $null -ne $property.Value) { return $property.Value }
    }
    return $null
}

function Get-AlmEnvironmentVariableTextValue {
    <#
    .SYNOPSIS
        Reads text from a string, localized label or wrapper object.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowNull()][object]$Value,
        [Parameter()][int]$Depth = 0
    )

    if ($null -eq $Value) { return '' }
    if ($Value -is [string]) { return $Value }
    if ($Value -is [guid] -or $Value -is [ValueType]) { return [string]$Value }
    if ($Depth -ge 4) { return '' }
    if ($Value -is [System.Collections.IDictionary] -or $Value -is [psobject]) {
        foreach ($candidate in @('Value', 'value', 'default', 'Default', 'description', 'Description', 'label', 'Label', 'UserLocalizedLabel', 'userlocalizedlabel')) {
            $nested = Get-AlmEnvironmentVariableMetadataValue -InputObject $Value -Name @($candidate)
            if ($null -eq $nested -or [object]::ReferenceEquals($nested, $Value)) { continue }
            $text = Get-AlmEnvironmentVariableTextValue -Value $nested -Depth ($Depth + 1)
            if (-not [string]::IsNullOrWhiteSpace($text)) { return $text }
        }
    }
    return ''
}

function Get-AlmEnvironmentVariableBoolean {
    <#
    .SYNOPSIS
        Converts Dataverse boolean, bit and string values to a boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter()][AllowNull()][object]$Value)

    if ($null -eq $Value) { return $false }
    if ($Value -is [bool]) { return $Value }
    if ($Value -is [ValueType]) {
        try { return [decimal]$Value -ne 0 } catch { return $false }
    }
    $text = ([string]$Value).Trim()
    return $text -in @('1', 'true', 'yes')
}

function ConvertFrom-AlmEnvironmentVariableInputControlConfig {
    <#
    .SYNOPSIS
        Parses environment-variable inputcontrolconfig JSON without losing unknown keys.
    .DESCRIPTION
        Accepts a raw JSON string or an already parsed map. The returned object exposes
        the top-level input control type, control settings (including custom error
        message) and validation settings. Invalid JSON is reported as unassessable.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter()][AllowNull()][object]$Value)

    $empty = [pscustomobject]@{
        HasConfiguration     = $false
        IsValid              = $true
        ParseError           = ''
        RawJson              = ''
        InputControlType     = ''
        CustomErrorMessage   = ''
        Control              = @{}
        Validation           = @{}
        HasValidationRules   = $false
        HasUnknownRules      = $false
        UnknownRules         = @()
    }
    if ($null -eq $Value) { return $empty }
    $parsed = $null
    $rawJson = ''
    if ($Value -is [string]) {
        $rawJson = $Value.Trim()
        if ([string]::IsNullOrWhiteSpace($rawJson)) { return $empty }
        try {
            $parsed = ConvertFrom-Json -InputObject $rawJson -AsHashtable -Depth 20 -ErrorAction Stop
        }
        catch {
            $empty.HasConfiguration = $true
            $empty.IsValid = $false
            $empty.ParseError = 'inputcontrolconfig is not valid JSON.'
            return $empty
        }
        if ($parsed -isnot [System.Collections.IDictionary]) {
            $empty.HasConfiguration = $true
            $empty.IsValid = $false
            $empty.ParseError = 'inputcontrolconfig must be a JSON object.'
            return $empty
        }
    }
    elseif ($Value -is [System.Collections.IDictionary]) {
        $parsed = $Value
        $rawJson = [string]$Value
    }
    else {
        $empty.HasConfiguration = $true
        $empty.IsValid = $false
        $empty.ParseError = 'inputcontrolconfig must be a JSON object or string.'
        return $empty
    }

    $controlValue = Get-AlmEnvironmentVariableMetadataValue -InputObject $parsed -Name @('control')
    $validationValue = Get-AlmEnvironmentVariableMetadataValue -InputObject $parsed -Name @('validation')
    $control = if ($controlValue -is [System.Collections.IDictionary]) { $controlValue } else { @{} }
    $validation = if ($validationValue -is [System.Collections.IDictionary]) { $validationValue } else { @{} }
    $inputControlType = Get-AlmEnvironmentVariableMetadataValue -InputObject $parsed -Name @('inputcontroltype')
    if ([string]::IsNullOrWhiteSpace([string]$inputControlType)) {
        $inputControlType = Get-AlmEnvironmentVariableMetadataValue -InputObject $control -Name @('inputcontroltype')
    }
    $customErrorMessage = Get-AlmEnvironmentVariableMetadataValue -InputObject $control -Name @('customerrormessage')
    if ([string]::IsNullOrWhiteSpace([string]$customErrorMessage)) {
        $customErrorMessage = Get-AlmEnvironmentVariableMetadataValue -InputObject $parsed -Name @('customerrormessage')
    }
    $validationRuleNames = @('minlength', 'maxlength', 'regex', 'minvalue', 'maxvalue', 'maxdecimalplaces')
    $hasValidationRules = $false
    $hasUnknownRules = $false
    $unknownRules = [System.Collections.Generic.List[string]]::new()
    foreach ($ruleName in $validationRuleNames) {
        $ruleValue = Get-AlmEnvironmentVariableMetadataValue -InputObject $validation -Name @($ruleName)
        if ($null -ne $ruleValue -and -not [string]::IsNullOrWhiteSpace([string]$ruleValue)) {
            $hasValidationRules = $true
        }
    }
    foreach ($key in @($validation.Keys | Sort-Object)) {
        if ([string]$key -in @($validationRuleNames)) { continue }
        $ruleValue = $validation[$key]
        if ($null -ne $ruleValue -and -not [string]::IsNullOrWhiteSpace([string]$ruleValue)) {
            $hasUnknownRules = $true
            [void]$unknownRules.Add([string]$key)
        }
    }
    if ([string](Get-AlmEnvironmentVariableMetadataValue -InputObject $control -Name @('minvalue')) -ne '' -or
        [string](Get-AlmEnvironmentVariableMetadataValue -InputObject $control -Name @('maxvalue')) -ne '') {
        $hasValidationRules = $true
    }
    return [pscustomobject]@{
        HasConfiguration     = $true
        IsValid              = $true
        ParseError           = ''
        RawJson              = $rawJson
        InputControlType     = ([string]$inputControlType).Trim().ToLowerInvariant()
        CustomErrorMessage   = (Get-AlmEnvironmentVariableTextValue -Value $customErrorMessage).Trim()
        Control              = $control
        Validation           = $validation
        HasValidationRules   = $hasValidationRules
        HasUnknownRules      = $hasUnknownRules
        UnknownRules         = @($unknownRules.ToArray())
    }
}

function Get-AlmEnvironmentVariableRuleValue {
    <#
    .SYNOPSIS
        Reads one validation rule from validation settings, falling back to control settings.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]$Config,
        [Parameter(Mandatory)][string]$RuleName,
        [Parameter()][switch]$AllowControlFallback
    )

    $value = Get-AlmEnvironmentVariableMetadataValue -InputObject $Config.Validation -Name @($RuleName)
    if ($null -eq $value -and $AllowControlFallback) {
        $value = Get-AlmEnvironmentVariableMetadataValue -InputObject $Config.Control -Name @($RuleName)
    }
    $present = $null -ne $value -and -not [string]::IsNullOrWhiteSpace([string]$value)
    return [pscustomobject]@{
        Present = $present
        Value   = $value
    }
}

function Get-AlmEnvironmentVariableDefinitionMetadata {
    <#
    .SYNOPSIS
        Normalizes environment-variable definition columns or exported XML fields.
    .DESCRIPTION
        Reads Dataverse record properties such as isrequired, hint, learnmoreurl and
        inputcontrolconfig without failing when older environments omit a column.
        Text fields stored as localized labels are reduced to their default text.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Environment-variable definition metadata is one normalized descriptor.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter()][AllowNull()][object]$Definition)

    $schemaName = Get-AlmEnvironmentVariableTextValue -Value (Get-AlmEnvironmentVariableMetadataValue -InputObject $Definition -Name @('schemaname', 'SchemaName'))
    $displayName = Get-AlmEnvironmentVariableTextValue -Value (Get-AlmEnvironmentVariableMetadataValue -InputObject $Definition -Name @('displayname', 'DisplayName'))
    $defaultValue = Get-AlmEnvironmentVariableTextValue -Value (Get-AlmEnvironmentVariableMetadataValue -InputObject $Definition -Name @('defaultvalue', 'DefaultValue'))
    $isRequired = Get-AlmEnvironmentVariableBoolean -Value (Get-AlmEnvironmentVariableMetadataValue -InputObject $Definition -Name @('isrequired', 'IsRequired'))
    $hint = Get-AlmEnvironmentVariableTextValue -Value (Get-AlmEnvironmentVariableMetadataValue -InputObject $Definition -Name @('hint', 'Hint'))
    $learnMoreUrl = Get-AlmEnvironmentVariableTextValue -Value (Get-AlmEnvironmentVariableMetadataValue -InputObject $Definition -Name @('learnmoreurl', 'LearnMoreUrl'))
    $rawConfig = Get-AlmEnvironmentVariableMetadataValue -InputObject $Definition -Name @('inputcontrolconfig', 'InputControlConfig')
    $config = ConvertFrom-AlmEnvironmentVariableInputControlConfig -Value $rawConfig
    return [pscustomobject]@{
        SchemaName         = $schemaName.Trim()
        DisplayName        = $(if ([string]::IsNullOrWhiteSpace($displayName)) { $schemaName } else { $displayName })
        DefaultValue       = $defaultValue
        IsRequired         = $isRequired
        Hint               = $hint
        LearnMoreUrl       = $learnMoreUrl
        InputControlConfig = if ($rawConfig -is [string]) { $rawConfig } elseif ($null -eq $rawConfig) { '' } else { [string]$rawConfig }
        InputControlType   = $config.InputControlType
        CustomErrorMessage = $config.CustomErrorMessage
        Config             = $config
        HasValidationRules = $config.HasValidationRules
        HasNewMetadata     = ($isRequired -or -not [string]::IsNullOrWhiteSpace($hint) -or -not [string]::IsNullOrWhiteSpace($learnMoreUrl) -or $config.HasConfiguration)
    }
}

function Get-AlmEnvironmentVariableXmlDocument {
    <#
    .SYNOPSIS
        Loads a solution XML file without DTD or external entity resolution.
    #>
    [CmdletBinding()]
    [OutputType([System.Xml.XmlDocument])]
    param([Parameter(Mandatory)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    try {
        $settings = [System.Xml.XmlReaderSettings]::new()
        $settings.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
        $settings.XmlResolver = $null
        $reader = [System.Xml.XmlReader]::Create($Path, $settings)
        try {
            $document = [System.Xml.XmlDocument]::new()
            $document.XmlResolver = $null
            $document.Load($reader)
            return $document
        }
        finally { $reader.Dispose() }
    }
    catch {
        return $null
    }
}

function Get-AlmEnvironmentVariableXmlElementText {
    <#
    .SYNOPSIS
        Reads the text of the first matching direct XML child element.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]$Node,
        [Parameter(Mandatory)][string]$LocalName
    )

    $child = @($Node.ChildNodes | Where-Object { $_.NodeType -eq [System.Xml.XmlNodeType]::Element -and $_.LocalName -ieq $LocalName } | Select-Object -First 1)
    if ($child.Count -eq 0) { return '' }
    $element = $child[0]
    $labelNode = @($element.ChildNodes | Where-Object { $_.NodeType -eq [System.Xml.XmlNodeType]::Element -and $_.LocalName -ieq 'label' } | Select-Object -First 1)
    if ($labelNode.Count -gt 0) {
        foreach ($attribute in @($labelNode[0].Attributes)) {
            if ($attribute.LocalName -in @('default', 'description') -and -not [string]::IsNullOrWhiteSpace([string]$attribute.Value)) {
                return ([string]$attribute.Value).Trim()
            }
        }
    }
    foreach ($attribute in @($element.Attributes)) {
        if ($attribute.LocalName -in @('default', 'description') -and -not [string]::IsNullOrWhiteSpace([string]$attribute.Value)) {
            return ([string]$attribute.Value).Trim()
        }
    }
    return ([string]$element.InnerText).Trim()
}

function ConvertFrom-AlmEnvironmentVariableDefinitionXml {
    <#
    .SYNOPSIS
        Converts an exported environmentvariabledefinition XML node to metadata.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]$Node,
        [Parameter()][AllowEmptyString()][string]$SolutionName = '',
        [Parameter()][AllowEmptyString()][string]$RelativePath = ''
    )

    $root = $Node
    if ($root.NodeType -eq [System.Xml.XmlNodeType]::Document) { $root = $root.DocumentElement }
    if ($null -eq $root) { return $null }
    if ($root.LocalName -ine 'environmentvariabledefinition') {
        $matching = @($root.SelectNodes(".//*[local-name()='environmentvariabledefinition']") | Select-Object -First 1)
        if ($matching.Count -eq 0) { return $null }
        $root = $matching[0]
    }
    $schemaName = ''
    foreach ($attribute in @($root.Attributes)) {
        if ($attribute.LocalName -ieq 'schemaname' -or $attribute.LocalName -ieq 'name') { $schemaName = ([string]$attribute.Value).Trim() }
    }
    if ([string]::IsNullOrWhiteSpace($schemaName)) {
        $schemaName = Get-AlmEnvironmentVariableXmlElementText -Node $root -LocalName 'schemaname'
    }
    $metadata = Get-AlmEnvironmentVariableDefinitionMetadata -Definition @{
        schemaname         = $schemaName
        displayname        = Get-AlmEnvironmentVariableXmlElementText -Node $root -LocalName 'displayname'
        defaultvalue       = Get-AlmEnvironmentVariableXmlElementText -Node $root -LocalName 'defaultvalue'
        isrequired         = Get-AlmEnvironmentVariableXmlElementText -Node $root -LocalName 'isrequired'
        hint               = Get-AlmEnvironmentVariableXmlElementText -Node $root -LocalName 'hint'
        learnmoreurl       = Get-AlmEnvironmentVariableXmlElementText -Node $root -LocalName 'learnmoreurl'
        inputcontrolconfig = Get-AlmEnvironmentVariableXmlElementText -Node $root -LocalName 'inputcontrolconfig'
    }
    $metadata | Add-Member -NotePropertyName SolutionName -NotePropertyValue $SolutionName -Force
    $metadata | Add-Member -NotePropertyName RelativePath -NotePropertyValue $RelativePath -Force
    return $metadata
}

function Get-AlmEnvironmentVariableValidationSummary {
    <#
    .SYNOPSIS
        Formats the configured input control and validation rules for guided setup messages.
    .DESCRIPTION
        Returns an empty string when no rules or input control are configured. Messages
        describe the rules and never include the supplied value.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()][object]$Definition)

    $metadata = Get-AlmEnvironmentVariableDefinitionMetadata -Definition $Definition
    $config = $metadata.Config
    if (-not $config.IsValid) { return "Validation settings are not readable: $($config.ParseError)" }
    if ($config.HasUnknownRules) { return "Validation settings contain unrecognized rules: $($config.UnknownRules -join ', ')" }
    $parts = [System.Collections.Generic.List[string]]::new()
    if (-not [string]::IsNullOrWhiteSpace($config.InputControlType)) {
        $parts.Add("Input control type: $($config.InputControlType)")
    }
    foreach ($rule in @(@{ Name = 'minlength'; Label = 'Minimum length' }, @{ Name = 'maxlength'; Label = 'Maximum length' }, @{ Name = 'regex'; Label = 'Regular expression' }, @{ Name = 'minvalue'; Label = 'Minimum value' }, @{ Name = 'maxvalue'; Label = 'Maximum value' }, @{ Name = 'maxdecimalplaces'; Label = 'Maximum decimal places' })) {
        $value = Get-AlmEnvironmentVariableRuleValue -Config $config -RuleName $rule.Name -AllowControlFallback:($rule.Name -in @('minvalue', 'maxvalue'))
        if ($value.Present) { $parts.Add("$($rule.Label): $($value.Value)") }
    }
    if (-not [string]::IsNullOrWhiteSpace($metadata.CustomErrorMessage)) {
        $parts.Add("Validation error message: $($metadata.CustomErrorMessage)")
    }
    return ($parts -join '; ')
}

function Test-AlmEnvironmentVariableValue {
    <#
    .SYNOPSIS
        Validates a supplied value against environment-variable definition metadata.
    .DESCRIPTION
        Applies text length, .NET regular expression, numeric range and decimal-place
        rules from inputcontrolconfig. Uses the definition's custom error message when
        present and otherwise builds a readable message naming the variable and rule.
        The actual supplied value is never included in the result.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][AllowNull()][object]$Definition,
        [Parameter()][AllowEmptyString()][string]$Value = '',
        [Parameter()][AllowEmptyString()][string]$Name = ''
    )

    $metadata = Get-AlmEnvironmentVariableDefinitionMetadata -Definition $Definition
    $variableName = if (-not [string]::IsNullOrWhiteSpace($Name)) { $Name } else { $metadata.SchemaName }
    $newResult = {
        param([string]$Status, [string]$Rule, [string]$Message = '', [string]$Reason = '')
        [pscustomobject]@{
            Status      = $Status
            IsValid     = ($Status -eq 'Valid')
            Rule        = $Rule
            Message     = $Message
            Reason      = $Reason
            SchemaName  = $variableName
        }
    }
    $config = $metadata.Config
    if (-not $config.IsValid) {
        return (& $newResult 'Unassessable' '' '' $config.ParseError)
    }

    $formatInvalid = {
        param([string]$Rule, [string]$Description)
        if (-not [string]::IsNullOrWhiteSpace($metadata.CustomErrorMessage)) {
            return (& $newResult 'Invalid' $Rule $metadata.CustomErrorMessage)
        }
        $subject = if ([string]::IsNullOrWhiteSpace($variableName)) { 'The value' } else { "Environment variable '$variableName' value" }
        $message = "$subject does not satisfy $Description."
        if (-not [string]::IsNullOrWhiteSpace($metadata.Hint)) {
            $message += " Use a value such as '$($metadata.Hint)'."
        }
        return (& $newResult 'Invalid' $Rule $message)
    }
    $unassessable = {
        param([string]$Reason)
        $message = if ([string]::IsNullOrWhiteSpace($variableName)) { "The environment variable validation settings could not be assessed: $Reason" } else { "Environment variable '$variableName' validation settings could not be assessed: $Reason" }
        return (& $newResult 'Unassessable' '' $message $Reason)
    }
    if ($config.HasUnknownRules) {
        return (& $unassessable "inputcontrolconfig contains unrecognized validation rules: $($config.UnknownRules -join ', ')")
    }

    $minLengthRule = Get-AlmEnvironmentVariableRuleValue -Config $config -RuleName 'minlength'
    $maxLengthRule = Get-AlmEnvironmentVariableRuleValue -Config $config -RuleName 'maxlength'
    foreach ($rule in @(@{ Name = 'minlength'; Data = $minLengthRule }, @{ Name = 'maxlength'; Data = $maxLengthRule })) {
        if (-not $rule.Data.Present) { continue }
        $parsedLength = 0
        if (-not [int]::TryParse([string]$rule.Data.Value, [System.Globalization.NumberStyles]::Integer, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$parsedLength) -or $parsedLength -lt 0) {
            return (& $unassessable "$($rule.Name) must be a non-negative whole number")
        }
        $rule.Data.Value = $parsedLength
    }
    if ($minLengthRule.Present -and $maxLengthRule.Present -and $minLengthRule.Value -gt $maxLengthRule.Value) {
        return (& $unassessable 'minlength cannot be greater than maxlength')
    }
    if ($minLengthRule.Present -and $Value.Length -lt $minLengthRule.Value) {
        return (& $formatInvalid 'minlength' "the minimum length $($minLengthRule.Value)")
    }
    if ($maxLengthRule.Present -and $Value.Length -gt $maxLengthRule.Value) {
        return (& $formatInvalid 'maxlength' "the maximum length $($maxLengthRule.Value)")
    }

    $regexRule = Get-AlmEnvironmentVariableRuleValue -Config $config -RuleName 'regex'
    if ($regexRule.Present) {
        $pattern = [string]$regexRule.Value
        try {
            $regularExpression = [regex]::new($pattern, [System.Text.RegularExpressions.RegexOptions]::None, [TimeSpan]::FromSeconds(2))
        }
        catch {
            return (& $unassessable "the regular expression is not valid: $($_.Exception.Message)")
        }
        try {
            if (-not $regularExpression.IsMatch($Value)) {
                return (& $formatInvalid 'regex' "the regular expression '$pattern'")
            }
        }
        catch [System.Text.RegularExpressions.RegexMatchTimeoutException] {
            return (& $unassessable 'the regular expression timed out while validating the value')
        }
    }

    $minValueRule = Get-AlmEnvironmentVariableRuleValue -Config $config -RuleName 'minvalue' -AllowControlFallback
    $maxValueRule = Get-AlmEnvironmentVariableRuleValue -Config $config -RuleName 'maxvalue' -AllowControlFallback
    $decimalPlacesRule = Get-AlmEnvironmentVariableRuleValue -Config $config -RuleName 'maxdecimalplaces'
    if ($minValueRule.Present -or $maxValueRule.Present -or $decimalPlacesRule.Present) {
        $minValue = $null
        $maxValue = $null
        $maxDecimalPlaces = $null
        foreach ($numericRule in @(@{ Name = 'minvalue'; Data = $minValueRule }, @{ Name = 'maxvalue'; Data = $maxValueRule })) {
            if (-not $numericRule.Data.Present) { continue }
            $parsedDecimal = [decimal]0
            if (-not [decimal]::TryParse([string]$numericRule.Data.Value, [System.Globalization.NumberStyles]::Number, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$parsedDecimal)) {
                return (& $unassessable "$($numericRule.Name) must be a decimal number")
            }
            if ($numericRule.Name -eq 'minvalue') { $minValue = $parsedDecimal } else { $maxValue = $parsedDecimal }
        }
        if ($decimalPlacesRule.Present) {
            $parsedPlaces = 0
            if (-not [int]::TryParse([string]$decimalPlacesRule.Value, [System.Globalization.NumberStyles]::Integer, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$parsedPlaces) -or $parsedPlaces -lt 0) {
                return (& $unassessable 'maxdecimalplaces must be a non-negative whole number')
            }
            $maxDecimalPlaces = $parsedPlaces
        }
        if ($null -ne $minValue -and $null -ne $maxValue -and $minValue -gt $maxValue) {
            return (& $unassessable 'minvalue cannot be greater than maxvalue')
        }
        $numericValue = [decimal]0
        if (-not [decimal]::TryParse($Value.Trim(), [System.Globalization.NumberStyles]::Number, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$numericValue)) {
            return (& $formatInvalid 'number' 'a decimal number')
        }
        if ($null -ne $minValue -and $numericValue -lt $minValue) {
            return (& $formatInvalid 'minvalue' "the minimum value $minValue")
        }
        if ($null -ne $maxValue -and $numericValue -gt $maxValue) {
            return (& $formatInvalid 'maxvalue' "the maximum value $maxValue")
        }
        if ($null -ne $maxDecimalPlaces) {
            $scale = ([decimal]::GetBits($numericValue)[3] -shr 16) -band 0x7F
            if ($scale -gt $maxDecimalPlaces) {
                return (& $formatInvalid 'maxdecimalplaces' "at most $maxDecimalPlaces decimal place(s)")
            }
        }
    }

    return (& $newResult 'Valid' '' '')
}

function Get-AlmEnvironmentVariableDefinitionFromSolutionPackage {
    <#
    .SYNOPSIS
        Reads environment-variable definitions and value components from a solution zip.
    .DESCRIPTION
        Scans the package for environmentvariabledefinition.xml and
        environmentvariablevalue.xml entries. Missing or unreadable packages return an
        unreadable result instead of throwing so preflight can report the gap.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter()][AllowEmptyString()][string]$SolutionName = ''
    )

    $definitions = [System.Collections.Generic.List[object]]::new()
    $valueComponents = [System.Collections.Generic.List[object]]::new()
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return [pscustomobject]@{ Definitions = @(); ValueComponents = @(); IsReadable = $false; ErrorMessage = 'Solution package was not found.' }
    }
    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
    $archive = $null
    try {
        $archive = [System.IO.Compression.ZipFile]::OpenRead($Path)
    }
    catch {
        return [pscustomobject]@{ Definitions = @(); ValueComponents = @(); IsReadable = $false; ErrorMessage = 'Solution package could not be opened as a zip archive.' }
    }
    try {
        foreach ($entry in @($archive.Entries)) {
            $entryName = ([string]$entry.FullName).Replace('\', '/')
            $leafName = [System.IO.Path]::GetFileName($entryName)
            if ($leafName -ieq 'environmentvariabledefinition.xml') {
                $fallbackSchemaName = [System.IO.Path]::GetFileName([System.IO.Path]::GetDirectoryName($entryName))
                if ([string]::IsNullOrWhiteSpace($fallbackSchemaName)) { $fallbackSchemaName = $entryName }
                try {
                    $reader = [System.IO.StreamReader]::new($entry.Open())
                    try { $xmlText = $reader.ReadToEnd() } finally { $reader.Dispose() }
                    $settings = [System.Xml.XmlReaderSettings]::new()
                    $settings.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
                    $settings.XmlResolver = $null
                    $stringReader = [System.IO.StringReader]::new($xmlText)
                    $xmlReader = [System.Xml.XmlReader]::Create($stringReader, $settings)
                    try {
                        $document = [System.Xml.XmlDocument]::new()
                        $document.XmlResolver = $null
                        $document.Load($xmlReader)
                    }
                    finally { $xmlReader.Dispose(); $stringReader.Dispose() }
                    $definition = ConvertFrom-AlmEnvironmentVariableDefinitionXml -Node $document -SolutionName $SolutionName -RelativePath $entryName
                    if ($null -ne $definition) { $definitions.Add($definition) }
                    foreach ($embeddedValue in @($document.SelectNodes(".//*[local-name()='EnvironmentVariableValue' or local-name()='environmentvariablevalue']"))) {
                        $valueComponents.Add([pscustomobject]@{
                                SolutionName = $SolutionName
                                SchemaName   = Get-AlmEnvironmentVariableXmlElementText -Node $embeddedValue -LocalName 'schemaname'
                                RelativePath = "$entryName#environmentvariablevalue"
                            })
                    }
                }
                catch {
                    $parseError = "Environment variable definition XML could not be read or parsed: $($_.Exception.Message)"
                    $definitions.Add([pscustomobject]@{
                            SchemaName         = $fallbackSchemaName
                            DisplayName        = $fallbackSchemaName
                            DefaultValue       = ''
                            IsRequired         = $false
                            Hint               = ''
                            LearnMoreUrl       = ''
                            InputControlConfig = ''
                            InputControlType   = ''
                            CustomErrorMessage = ''
                            Config             = [pscustomobject]@{ HasConfiguration = $true; IsValid = $false; ParseError = $parseError; InputControlType = ''; CustomErrorMessage = ''; Control = @{}; Validation = @{}; HasValidationRules = $false; HasUnknownRules = $false; UnknownRules = @() }
                            HasValidationRules = $false
                            HasNewMetadata     = $false
                            SolutionName       = $SolutionName
                            RelativePath       = $entryName
                        })
                }
            }
            elseif ($leafName -ieq 'environmentvariablevalue.xml' -or $entryName -match '(?i)(^|/)environmentvariablevalue(/|$)') {
                $schemaName = ''
                if ($leafName -ieq 'environmentvariablevalue.xml') {
                    try {
                        $reader = [System.IO.StreamReader]::new($entry.Open())
                        try { $xmlText = $reader.ReadToEnd() } finally { $reader.Dispose() }
                        if ($xmlText -match '(?is)<(?:[\w-]+:)?schemaname[^>]*>\s*([^<\s]+)\s*<') { $schemaName = $Matches[1] }
                        elseif ($xmlText -match '(?i)schemaname\s*=\s*"([^"]+)"') { $schemaName = $Matches[1] }
                    }
                    catch {
                        Write-Verbose "Could not read environment variable value '$entryName': $($_.Exception.Message)"
                    }
                }
                $valueComponents.Add([pscustomobject]@{
                        SolutionName  = $SolutionName
                        SchemaName    = $schemaName
                        RelativePath  = $entryName
                    })
            }
            elseif ($leafName -ieq 'customizations.xml') {
                try {
                    $reader = [System.IO.StreamReader]::new($entry.Open())
                    try { $xmlText = $reader.ReadToEnd() } finally { $reader.Dispose() }
                    $settings = [System.Xml.XmlReaderSettings]::new()
                    $settings.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
                    $settings.XmlResolver = $null
                    $stringReader = [System.IO.StringReader]::new($xmlText)
                    $xmlReader = [System.Xml.XmlReader]::Create($stringReader, $settings)
                    try {
                        $document = [System.Xml.XmlDocument]::new()
                        $document.XmlResolver = $null
                        $document.Load($xmlReader)
                    }
                    finally { $xmlReader.Dispose(); $stringReader.Dispose() }
                    foreach ($definitionNode in @($document.SelectNodes("//*[local-name()='EnvironmentVariableDefinition' or local-name()='environmentvariabledefinition']"))) {
                        $definition = ConvertFrom-AlmEnvironmentVariableDefinitionXml -Node $definitionNode -SolutionName $SolutionName -RelativePath "$entryName#environmentvariabledefinition"
                        if ($null -ne $definition) { $definitions.Add($definition) }
                    }
                    foreach ($valueNode in @($document.SelectNodes("//*[local-name()='EnvironmentVariableValue' or local-name()='environmentvariablevalue']"))) {
                        $valueComponents.Add([pscustomobject]@{
                                SolutionName = $SolutionName
                                SchemaName   = Get-AlmEnvironmentVariableXmlElementText -Node $valueNode -LocalName 'schemaname'
                                RelativePath = "$entryName#environmentvariablevalue"
                            })
                    }
                }
                catch {
                    # An unreadable customizations.xml is ignored here; solution manifest
                    # validation reports malformed packages before deployment.
                    Write-Verbose "Could not read environment-variable definitions from '$entryName': $($_.Exception.Message)"
                }
            }
        }
    }
    finally {
        $archive.Dispose()
    }
    return [pscustomobject]@{
        Definitions     = @($definitions.ToArray() | Sort-Object SchemaName)
        ValueComponents = @($valueComponents.ToArray() | Sort-Object RelativePath)
        IsReadable      = $true
        ErrorMessage    = ''
    }
}

function Get-AlmEnvironmentVariableDefinitionFromSolutionSource {
    <#
    .SYNOPSIS
        Reads environment-variable definitions and value components from an unpacked solution folder.
    .DESCRIPTION
        Used by repository diagnostics without a Dataverse connection. Recognizes the
        component-file layout (environmentvariabledefinition.xml and
        environmentvariablevalue.xml anywhere below the solution folder) and embedded
        EnvironmentVariableDefinition or EnvironmentVariableValue nodes in
        customizations.xml.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$SolutionPath,
        [Parameter()][AllowEmptyString()][string]$SolutionName = ''
    )

    $definitions = [System.Collections.Generic.List[object]]::new()
    $valueComponents = [System.Collections.Generic.List[object]]::new()
    if (-not (Test-Path -LiteralPath $SolutionPath -PathType Container)) {
        return [pscustomobject]@{ Definitions = @(); ValueComponents = @() }
    }
    $seenDefinitionPaths = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($file in @(Get-ChildItem -LiteralPath $SolutionPath -Recurse -File -ErrorAction SilentlyContinue)) {
        if ($file.Name -ine 'environmentvariabledefinition.xml' -and $file.Name -ine 'environmentvariablevalue.xml') { continue }
        $relativePath = [System.IO.Path]::GetRelativePath($SolutionPath, $file.FullName).Replace('\', '/')
        if ($file.Name -ieq 'environmentvariabledefinition.xml') {
            if (-not $seenDefinitionPaths.Add($relativePath)) { continue }
            $document = Get-AlmEnvironmentVariableXmlDocument -Path $file.FullName
            $definition = if ($null -ne $document) { ConvertFrom-AlmEnvironmentVariableDefinitionXml -Node $document -SolutionName $SolutionName -RelativePath $relativePath } else { $null }
            if ($null -ne $definition) { $definitions.Add($definition) }
        }
        else {
            $schemaName = ''
            $document = Get-AlmEnvironmentVariableXmlDocument -Path $file.FullName
            if ($null -ne $document -and $null -ne $document.DocumentElement) {
                $schemaName = Get-AlmEnvironmentVariableXmlElementText -Node $document.DocumentElement -LocalName 'schemaname'
            }
            $valueComponents.Add([pscustomobject]@{
                    SolutionName  = $SolutionName
                    SchemaName    = $schemaName
                    RelativePath  = $relativePath
                })
        }
    }
    $seenCustomizationsPaths = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($customizationsRelativePath in @('customizations.xml', 'Other/Customizations.xml', 'Other/customizations.xml')) {
        $customizationsPath = Join-Path $SolutionPath $customizationsRelativePath
        if (-not (Test-Path -LiteralPath $customizationsPath -PathType Leaf)) { continue }
        if (-not $seenCustomizationsPaths.Add([System.IO.Path]::GetFullPath($customizationsPath))) { continue }
        $document = Get-AlmEnvironmentVariableXmlDocument -Path $customizationsPath
        if ($null -eq $document) { continue }
        foreach ($definitionNode in @($document.SelectNodes("//*[local-name()='EnvironmentVariableDefinition']"))) {
            $relativePath = "$customizationsRelativePath#environmentvariabledefinition:$($definitions.Count + 1)"
            $definition = ConvertFrom-AlmEnvironmentVariableDefinitionXml -Node $definitionNode -SolutionName $SolutionName -RelativePath $relativePath
            if ($null -ne $definition) { $definitions.Add($definition) }
        }
        foreach ($valueNode in @($document.SelectNodes("//*[local-name()='EnvironmentVariableValue']"))) {
            $schemaName = Get-AlmEnvironmentVariableXmlElementText -Node $valueNode -LocalName 'schemaname'
            $valueComponents.Add([pscustomobject]@{
                    SolutionName  = $SolutionName
                    SchemaName    = $schemaName
                    RelativePath  = "$customizationsRelativePath#environmentvariablevalue:$($valueComponents.Count + 1)"
                })
        }
    }
    return [pscustomobject]@{
        Definitions     = @($definitions.ToArray() | Sort-Object SchemaName, RelativePath)
        ValueComponents = @($valueComponents.ToArray() | Sort-Object RelativePath)
    }
}

function Get-AlmArtifactEnvironmentVariableDefinition {
    <#
    .SYNOPSIS
        Reads environment-variable definitions from the selected solution packages in an artifact.
    .DESCRIPTION
        Selects managed or unmanaged packages the same way DEPLOY does so preflight and
        Environment Analysis inspect the definitions a deployment will actually import.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$ArtifactsPath,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter()][switch]$UseUnmanagedSolutions
    )

    $definitions = [System.Collections.Generic.List[object]]::new()
    $valueComponents = [System.Collections.Generic.List[object]]::new()
    $unreadablePackages = [System.Collections.Generic.List[object]]::new()
    if ($Config.Contains('solutions') -and $null -ne $Config['solutions']) {
        foreach ($solutionConfig in @($Config['solutions'])) {
            if ($solutionConfig -isnot [System.Collections.IDictionary]) { continue }
            $selection = Get-AlmSolutionPackageSelection -SolutionConfig $solutionConfig -UseUnmanagedSolutions:$UseUnmanagedSolutions
            $packagePath = Join-Path (Join-Path $ArtifactsPath 'solutions') $selection.FileName
            $result = Get-AlmEnvironmentVariableDefinitionFromSolutionPackage -Path $packagePath -SolutionName $selection.Name
            if (-not $result.IsReadable) {
                $unreadablePackages.Add([pscustomobject]@{
                        SolutionName = [string]$selection.Name
                        FileName     = [string]$selection.FileName
                        ErrorMessage = [string]$result.ErrorMessage
                    })
                continue
            }
            foreach ($definition in @($result.Definitions)) {
                $definition | Add-Member -NotePropertyName SolutionName -NotePropertyValue $selection.Name -Force
                $definitions.Add($definition)
            }
            foreach ($valueComponent in @($result.ValueComponents)) { $valueComponents.Add($valueComponent) }
        }
    }
    return [pscustomobject]@{
        Definitions        = @($definitions.ToArray())
        ValueComponents    = @($valueComponents.ToArray())
        UnreadablePackages = @($unreadablePackages.ToArray())
    }
}
