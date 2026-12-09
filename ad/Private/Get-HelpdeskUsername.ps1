function ConvertTo-HelpdeskUsernameBase {
    <#
    .SYNOPSIS
    Turns a name into a username: first initial + last name, lowercase, a-z only.
    .EXAMPLE
    ConvertTo-HelpdeskUsernameBase -FirstName 'José' -LastName "O'Brien"   # jobrien
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)] [AllowEmptyString()] [string] $FirstName,
        [Parameter(Mandatory)] [AllowEmptyString()] [string] $LastName
    )

    $first = ConvertTo-HelpdeskAsciiLetter -Text $FirstName
    $last = ConvertTo-HelpdeskAsciiLetter -Text $LastName
    if (-not $first -or -not $last) {
        throw "Name '$FirstName $LastName' has no letters to build a username from."
    }
    $first.Substring(0, 1) + $last
}

function ConvertTo-HelpdeskAsciiLetter {
    # 'Núñez' -> 'nunez': split accents off their letters, drop the accents,
    # then keep only a-z. This also drops apostrophes, hyphens and spaces.
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Text)

    $decomposed = $Text.Normalize([Text.NormalizationForm]::FormD)
    $kept = foreach ($char in $decomposed.ToCharArray()) {
        if ([Globalization.CharUnicodeInfo]::GetUnicodeCategory($char) -ne 'NonSpacingMark') { $char }
    }
    (-join $kept).ToLowerInvariant() -replace '[^a-z]', ''
}

function Get-HelpdeskUsername {
    <#
    .SYNOPSIS
    Finds a free username in AD: jdoe, then jdoe2, jdoe3, ...
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)] [string] $FirstName,
        [Parameter(Mandatory)] [string] $LastName
    )

    $base = ConvertTo-HelpdeskUsernameBase -FirstName $FirstName -LastName $LastName
    foreach ($n in 1..99) {
        $candidate = if ($n -eq 1) { $base } else { "$base$n" }
        # Safe to put in the filter: candidate holds only a-z and 0-9.
        $taken = Get-ADUser -Filter "SamAccountName -eq '$candidate'"
        if (-not $taken) { return $candidate }
    }
    throw "No free username left for '$base' (tried up to ${base}99)."
}
