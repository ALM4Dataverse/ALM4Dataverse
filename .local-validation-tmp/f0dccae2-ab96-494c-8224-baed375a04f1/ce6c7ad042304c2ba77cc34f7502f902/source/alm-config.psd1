@{
    solutions = @(@{ name = 'Example'; solutionCheck = @{ enabled = $false } })
    build = @{ versionCollisionGuard = $false; parallel = $false }
    modules = @(
        @{ type = 'bicep'; path = 'infra/main.bicep'; scope = @{ type = 'resourceGroup'; subscriptionId = 'ALM_PACKAGING_SUB'; resourceGroup = 'ALM_PACKAGING_RG' } }
        @{ type = 'terraform'; path = 'infra/app'; scope = @{ type = 'resourceGroup'; subscriptionId = 'ALM_PACKAGING_SUB'; resourceGroup = 'ALM_PACKAGING_RG' } }
    )
    assets = @('infra', 'infra/app', 'infra/shared', 'data/records/nested')
    data = @(@{ tableName = 'example_record'; path = 'data/records' })
    hooks = @{}
}
