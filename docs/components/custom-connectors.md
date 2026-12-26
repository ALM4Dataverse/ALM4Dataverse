# Custom Connectors

Put a custom connector in its own solution and deploy it before anything that uses it. That one decision
prevents most custom connector release failures. The rest come from connections and sharing, which you
set up separately in every environment.

| Question | Answer |
| --- | --- |
| What travels in the solution? | The connector definition and the environment variables it refers to. |
| What doesn't? | Credentials, connections, consent, sharing and role assignments. |
| What do you prepare in each target? | An application registration or API key, environment-variable values, and then a connection. |
| What order? | Connector solution, connection and sharing, then the solutions that use it. |
| How do you know it works? | A flow that uses the connector calls a harmless operation and reaches the right API host. |

## Give The Connector Its Own Solution

Azure must register the connector before a flow or connection reference can use it. If they're all in one
solution, the registration may not be ready and
[the import can fail](https://learn.microsoft.com/en-us/connectors/custom-connectors/customconnectorssolutions).
Listing the connector solution first gives DEPLOY the right import order. Use **Move up** in guided setup's
**Configure solutions** step, or the CLI:

```powershell
./alm4d.ps1 solution add ContosoConnectors
./alm4d.ps1 solution move ContosoConnectors --before ContosoSuppliers
```

<details>
<summary>Config file equivalent</summary>

```powershell
@{
    solutions = @(
        @{ name = 'ContosoConnectors' }
        @{ name = 'ContosoSuppliers' }
    )
}
```

</details>

- Create the connector in that solution, or add it there before exporting anything that references it.
- Keep connection references with the flows that use them, not with the connector.
- Check that no consuming solution also contains the connector. One solution should own it.
- Don't rely on Dataverse to report a missing connector. Microsoft lists untracked dependencies as a
  limitation of custom connectors in solutions.

If several repositories use the connector, one repository should own and release it. See
[solutions](../concepts/solutions.md) for how to share a base solution.

## The First Deployment Takes Two Steps

You can't create a connection until the connector exists in the target, and you can't bind a connection
reference until you have the connection's ID. A single first release containing both solutions therefore
gets stuck between them.

For each new environment:

1. **Deploy the connector solution by itself.** Configure only that solution, then build and deploy it.
2. **Create and authorize the connection** in the target. This may need someone to sign in and consent.
3. **Share what people need.** Share the connection with the application user that turns flows on.
   [Connections and ownership](flows.md#prepare-connections-and-ownership) explains which account needs
   what. Share the connector with anyone who must create their own connection.
4. **[Enter the connection ID](../setup/dataverse-runtime-values.md)** in the target's environment
   values.
5. **Add the consuming solutions and deploy them.**

Later releases can carry both solutions together because the connection already exists. Repeat the first
four steps when you add an environment.

## Change The Host And Credentials For Each Target

Use environment variables for the host, base URL, client ID, client secret, login URL and refresh URL.
Refer to them on the connector's **General** and **Security** pages by schema name:

```text
@environmentVariables("contoso_SuppliersApiHost")
```

- Keep the variable definitions in the connector solution and supply their
  [values for each target](../setup/dataverse-runtime-values.md).
- Prefer a separate application registration for each environment, so a leaked test secret can't open
  production.
- Store client secrets and API keys in Azure Key Vault and use a **Secret** variable. A **Text** variable
  isn't encrypted.
- Don't use environment variables in actions, triggers or policies.
  [They aren't supported there](https://learn.microsoft.com/en-us/connectors/custom-connectors/environment-variables).
  Pass the value as an input from the flow, or let an API gateway choose the backend.

> [!IMPORTANT]
> **Changing a value doesn't change the connector.** The connector reads environment variables when it's
> saved, and DEPLOY skips a solution version that's already installed. After changing a host or secret
> outside a release, open the connector in the target, save it again and test it. Update the stored target
> value as well, so the next release doesn't bring the old one back.

## Check It Works

The test page in the connector editor uses whichever connection you choose there. It doesn't prove that
your flow has the right one. Run the flow itself, call an operation that changes nothing, and check the
API's own log for the expected host and identity.

Canvas apps have an extra limitation: they
[don't recognize connection references on custom connectors](canvas-apps.md#connections-work-differently-from-flows).

## When Something Goes Wrong

| Symptom | Check first |
| --- | --- |
| Import fails on a connection reference or flow | Whether the connector is already installed from a separate solution, and whether you supplied a connection ID. |
| Calls reach the development API | A fixed host in the definition, or a connector that wasn't saved after its value changed. |
| Users see the connector but can't use it | Sharing. Until it's shared, others see little more than its description and authentication type. |
| Calls suddenly return authentication errors | An expired client secret or an authorization that needs renewing. |
| The connector breaks after copying an environment | Copied environments need a [new connection reference to the new connector](https://learn.microsoft.com/en-us/power-platform/admin/copy-environment#custom-connectors). |
