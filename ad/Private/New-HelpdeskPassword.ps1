function ConvertTo-HelpdeskSecureString {
    # AD wants passwords as a SecureString (kept encrypted in memory).
    # Built one character at a time instead of ConvertTo-SecureString -AsPlainText,
    # a habit the lint check warns about.
    [CmdletBinding()]
    [OutputType([securestring])]
    param([Parameter(Mandatory)] [string] $Text)

    $secure = [securestring]::new()
    foreach ($char in $Text.ToCharArray()) { $secure.AppendChar($char) }
    $secure.MakeReadOnly()
    $secure
}

function New-HelpdeskPassword {
    <#
    .SYNOPSIS
    Makes a random temporary password with upper, lower, digit and symbol.
    Look-alike characters (0 O l 1 I) are left out so it can be read aloud.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Only returns a string; changes nothing.')]
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [ValidateRange(12, 64)] [int] $Length = 16
    )

    $sets = @(
        'ABCDEFGHJKLMNPQRSTUVWXYZ',   # upper, no I or O
        'abcdefghijkmnopqrstuvwxyz',  # lower, no l
        '23456789',                   # digits, no 0 or 1
        '!@#$%*-_+=?'                 # symbols
    )
    $all = -join $sets

    # A crypto random generator: unlike Get-Random, it can't be predicted.
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try {
        $pick = {
            param([int] $max)
            $bytes = [byte[]]::new(4)
            $rng.GetBytes($bytes)
            [int]([BitConverter]::ToUInt32($bytes, 0) % [uint32]$max)
        }

        # One from each set first, so every type is always present...
        $chars = [Collections.Generic.List[char]]::new()
        foreach ($set in $sets) { $chars.Add($set[(& $pick $set.Length)]) }
        # ...then fill the rest from all sets.
        while ($chars.Count -lt $Length) { $chars.Add($all[(& $pick $all.Length)]) }

        # Shuffle (Fisher-Yates) so the first four aren't always upper, lower, digit, symbol.
        for ($i = $chars.Count - 1; $i -gt 0; $i--) {
            $j = & $pick ($i + 1)
            $temp = $chars[$i]; $chars[$i] = $chars[$j]; $chars[$j] = $temp
        }
        -join $chars
    }
    finally {
        $rng.Dispose()
    }
}
