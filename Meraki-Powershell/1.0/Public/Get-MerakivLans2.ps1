function Get-MerakiVLans {
    <#
    .SYNOPSIS
        Retrieves vLan information from Meraki networks.

    .DESCRIPTION
        This function fetches vLan details for one or all organizations within your Meraki dashboard.
        You can choose to retrieve data for a specific organization or all organizations at once.
        The results can be displayed in the console or saved as a CSV file.

        Each row also reports the Group Policy applied to the vLan. Meraki stores that policy on the
        vLan itself (groupPolicyId), so the value arrives in the appliance/vlans payload this function
        already requests; the policy id is then resolved to a name. Resolving names needs one policy
        lookup per organization and one group policy lookup per network (never one per vLan).

    .PARAMETER ShowOutput
        If specified, displays the vLan information in the console using Out-GridView.

    .PARAMETER NoSave
        If specified, does not save the vLan information to a CSV file, instead shows in the console using Out-GridView.

    .PARAMETER All
        If specified, fetches vLans from all organizations. Otherwise, prompts for selection.

    .PARAMETER Company
        If specified, fetches vLan from all organizations that match the pattern of the name provided.

    .EXAMPLE
        Get-MerakiVLans

        Fetches vLan data for a single organization (prompts for selection) and saves it to csv.

    .EXAMPLE
        Get-MerakiVLans -All

        Fetches vLan data for all organizations and saves it to csv.

    .EXAMPLE
        Get-MerakiVLans -ShowOutput

        Fetches vLan data for a single organization (prompts for selection) and displays it in the console.

    .EXAMPLE
        Get-MerakiVLans -Company "Contoso"

        Fetches vLan data for any company with Contoso in the organization's name

    .EXAMPLE
        Get-MerakiVLans -Company "Contoso" -NoSave

        Fetches vLan data for Contoso, including the Group Policy applied to each vLan, and displays it
        in the console.

    .OUTPUTS
        Each row carries a GroupPolicy column holding the name of the group policy applied to the vLan.
        It is empty when no policy is set on the vLan, or when the name could not be resolved.

    .NOTES
        This function requires that you have ran Initialize-MerakiAPI and provided an API Key
        Ensure your API key has the necessary permissions to access organization and network data.
    #>

    param (
        [switch]$ShowOutPut,
        [switch]$NoSave,
        [switch]$All,
        [String]$Company = $null
    )

    # Setup Variables
    $AllvLans = @()
    $InfoType = "vLans"

    if ($All) {
        $Organizations = Get-MerakiOrganizations -All
        $SaveLocation = ($SaveFolderPath + "\AllOrgs")
    } elseif ($Company) {
        # If -Company "Company Name" Get companies that match
        $Organizations = Get-MerakiOrganizations -Company $Company
        if ($Organizations -eq $null) {
            # Exit if no companies found
            Write-Host "No Companies found matching: $Company"
            Write-Host "Exiting"
            return
        }
        $SaveLocation = ($SaveFolderPath + "\" + $Company)
        } else {
            $Organizations = Get-MerakiOrganizations
            $SaveLocation = ($SaveFolderPath + "\" + $Organizations.Name)
        }

    if ($global:OrgErrorStatus -ne "Good") {
        Write-Host $global:OrgErrorStatus
        return
        }

    foreach ($Organization in $Organizations) {
        Write-Host ("Collecting $InfoType from: " + $Organization.Name)
        $NetworksURI = ($OrganizationURI + $Organization.id + "/networks")

        # Organization-wide group policies, once per organization.
        # These carry the policy name; the vLan only carries groupPolicyId.
        $OrganizationPolicyNames = @{}
        $PolicyUri = "https://api.meraki.com/api/v1/organizations/" + $Organization.id + "/policies/global/group/policies?perPage=100"
        $PolicyPageCount = 0
        while ($PolicyUri -and $PolicyPageCount -lt 20) {
            $PolicyPageCount++
            try {
                $PolicyPage = Invoke-WebRequest -Method Get -Uri $PolicyUri -Headers $Header -UseBasicParsing -ErrorAction Stop
            } catch {
                # Organization-wide policies are not exposed on every dashboard, so keep going without names
                Write-Host ("  Group Policy names unavailable for " + $Organization.Name)
                break
            }

            $PolicyBody = $PolicyPage.Content | ConvertFrom-Json
            if ($PolicyBody.items) { $PolicyItems = $PolicyBody.items } else { $PolicyItems = $PolicyBody }
            foreach ($Policy in $PolicyItems) {
                $PolicyId = [string]$Policy.policyId
                if ($PolicyId) { $OrganizationPolicyNames[$PolicyId] = [string]$Policy.name }
            }

            # Follow the Link header when the policy list is paged
            $PolicyLink = @($PolicyPage.Headers["Link"]) -join ","
            if ($PolicyLink -match '<([^>]+)>\s*;\s*rel="next"') {
                $PolicyUri = $Matches[1]
            } else {
                $PolicyUri = $null
            }
        }

        try {
            $Networks = Invoke-RestMethod -Method Get -Uri $NetworksURI -Headers $Header -ErrorAction SilentlyContinue
        } catch {
            $Networks = $null
        }

        foreach ($Network in $Networks) {
            $Devcie = ""
            $DeviceUrl = "https://api.meraki.com/api/v1/networks/" + $Network.id +"/devices"
            $Devices = Invoke-RestMethod -Method Get -Uri $DeviceUrl -Headers $Header -ErrorAction SilentlyContinue
            $Device = $Devices | Where-Object {$_.model -like "MX*"}

            # Network group policies, once per network rather than once per vLan
            $NetworkPolicyNames = @{}
            $NetworkPolicyCount = 0
            try {
                $NetworkPolicies = Invoke-RestMethod -Method Get -Uri ("https://api.meraki.com/api/v1/networks/" + $Network.id + "/groupPolicies") -Headers $Header -ErrorAction Stop
                foreach ($NetworkPolicy in $NetworkPolicies) {
                    $NetworkPolicyId = [string]$NetworkPolicy.groupPolicyId
                    if ($NetworkPolicyId) { $NetworkPolicyCount++ }

                    # The published response schema for /networks/{id}/groupPolicies does not list
                    # 'name', but the API does return it for network group policies. Read it when
                    # it is present so the policy shows a name and not just an id.
                    if ($NetworkPolicyId -and $NetworkPolicy.PSObject.Properties["name"] -and $NetworkPolicy.name) {
                        $NetworkPolicyNames[$NetworkPolicyId] = [string]$NetworkPolicy.name
                    }
                }
            } catch {
                Write-Host ("  Group Policies unavailable for " + $Network.Name)
            }

            if ($NetworkPolicyCount -gt 0 -and $NetworkPolicyNames.Count -eq 0) {
                Write-Host ("  " + $Network.Name + ": dashboard returned no Group Policy names for " + $NetworkPolicyCount + " network policies")
            }

            if ($Network.productTypes -eq "appliance") {
                $vLansURI = "https://api.meraki.com/api/v1/networks/" + $Network.id +"/appliance/vlans"

                try {
                    $vLans = Invoke-RestMethod -Method Get -Uri $vLansURI -Headers $Header -ErrorAction SilentlyContinue
                    foreach ($vLan in $vLans) {
                        $vLanInformation = [ordered]@{
                            Organization = $Organization.Name
                            Network = $Network.Name
                            Device = ($Device.Name -split " ") -join ","
                            Model = ($Device.model -split " ") -join ","
                            WanIP1 = ($Device.wan1Ip -split " ") -join ","
                            WanIP2 = ($Device.wan2Ip -split " ") -join ","
                            vLanID = $vLan.id
                            vLanName = $vLan.Name
                            vLanInterfaceIP = $vLan.applianceIp
                            Subnet = $vLan.subnet
                        }

                        $vLanPolicyId = [string]$vLan.groupPolicyId
                        $vLanPolicyName = ""
                        if ($vLanPolicyId) {
                            if ($OrganizationPolicyNames.ContainsKey($vLanPolicyId)) {
                                $vLanPolicyName = $OrganizationPolicyNames[$vLanPolicyId]
                            } elseif ($NetworkPolicyNames.ContainsKey($vLanPolicyId)) {
                                $vLanPolicyName = $NetworkPolicyNames[$vLanPolicyId]
                            }
                        }
                        $vLanInformation["GroupPolicy"] = $vLanPolicyName

                        $AllvLans += [PSCustomObject]$vLanInformation
                    }
                } catch {
                    Write-Host ($Organization.Name + ": " + $Network.Name + ": Has no $InfoType" )
                }
            }
        }
    }

    if (($ShowOutPut) -or ($NoSave)) {
        $AllvLans | Out-GridView
    }

    if ((!$NoSave)) {
        Write-Host ("Saving $InfoType informtion to: " + ($SaveLocation + "-" + ($InfoType -replace " ","-") + ".csv"))
        $AllvLans | Export-Csv -Path ($SaveLocation + "-" + ($InfoType -replace " ","-") + ".csv") -NoTypeInformation
    }
}
