package com.aquariumchecker

/** Aquarium device manufacturers the app can (or will be able to) connect to. */
enum class SupportedBrand(val displayName: String, val description: String) {
    CHIHIROS("Chihiros", "LED lights and dosing pumps"),
    EHEIM("EHEIM", "Filters, heaters and smart devices"),
    ;

    companion object {
        /** Finds a brand by name, ignoring case and surrounding whitespace. */
        fun fromName(name: String): SupportedBrand? =
            entries.firstOrNull { it.displayName.equals(name.trim(), ignoreCase = true) }
    }
}
