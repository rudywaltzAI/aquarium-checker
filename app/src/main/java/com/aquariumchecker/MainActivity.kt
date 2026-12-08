package com.aquariumchecker

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Card
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.tooling.preview.Preview
import androidx.compose.ui.unit.dp

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent {
            MaterialTheme {
                HomeScreen(versionName = BuildConfig.VERSION_NAME)
            }
        }
    }
}

@Composable
fun HomeScreen(versionName: String) {
    Scaffold(modifier = Modifier.fillMaxSize()) { innerPadding ->
        Column(
            modifier = Modifier
                .padding(innerPadding)
                .padding(16.dp)
                .fillMaxSize(),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Text("Aquarium Checker", style = MaterialTheme.typography.headlineMedium)
            Text("Supported devices", style = MaterialTheme.typography.titleMedium)
            SupportedBrand.entries.forEach { brand -> BrandCard(brand) }
            Spacer(modifier = Modifier.weight(1f))
            Text("Version $versionName", style = MaterialTheme.typography.bodySmall)
        }
    }
}

@Composable
private fun BrandCard(brand: SupportedBrand) {
    Card(modifier = Modifier.fillMaxWidth()) {
        Column(modifier = Modifier.padding(16.dp)) {
            Text(brand.displayName, style = MaterialTheme.typography.titleLarge)
            Text(brand.description, style = MaterialTheme.typography.bodyMedium)
            Text("Not connected", style = MaterialTheme.typography.labelMedium)
        }
    }
}

@Preview(showBackground = true)
@Composable
private fun HomeScreenPreview() {
    MaterialTheme { HomeScreen(versionName = "preview") }
}
