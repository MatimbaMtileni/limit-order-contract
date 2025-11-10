{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE TypeApplications #-}

module LimitOrder.OffChain where

import Plutus.V2.Ledger.Api
import Plutus.V2.Ledger.Contexts
import Plutus.Contract
import Plutus.Trace
import Ledger (PaymentPubKeyHash(..))
import Ledger.Constraints as Constraints
import Ledger.Tx (getCardanoTxId)
import qualified Ledger.Typed.Scripts as Scripts
import qualified Plutus.Script.Utils.V2.Typed.Scripts as Scripts
import Control.Monad (void)
import qualified Data.Map as Map

import LimitOrder.Types
import LimitOrder.Validator
import LimitOrder.Helpers

-- Script instance for the order validator
data Order
instance Scripts.ValidatorTypes Order where
    type instance DatumType Order = OrderDatum
    type instance RedeemerType Order = OrderAction

orderScript :: OrderParams -> Scripts.TypedValidator Order
orderScript params = Scripts.mkTypedValidator @Order
    ($$(PlutusTx.compile [|| mkOrderValidator ||])
        `PlutusTx.applyCode` PlutusTx.liftCode params)
    $$(PlutusTx.compile [|| wrap ||])
  where
    wrap = Scripts.mkUntypedValidator

-- Create a new limit order
createLimitOrder
    :: OrderParams
    -> AssetClass  
    -> AssetClass    
    -> OrderSide
    -> Integer     
    -> Integer     
    -> Integer    
    -> TimeInForce
    -> Maybe POSIXTime
    -> Bool       
    -> Integer     
    -> Contract w s Text ()
createLimitOrder params base quote side priceNum priceDen qty tif expiration partialFill feeBps = do
    ownPkh <- ownPaymentPubKeyHash
    let owner = unPaymentPubKeyHash ownPkh
        datum = createOrderDatum owner base quote side priceNum priceDen qty tif expiration partialFill feeBps (opFeeRecipient params)
        
        -- Calculate required value to lock
        orderValue = case side of
            Buy -> assetClassValue quote (qty * priceNum `quotient` priceDen)  
            Sell -> assetClassValue base qty  
        
        -- Add minimum ADA
        minAda = lovelaceValueOf (opMinOrderValue params)
        totalValue = orderValue <> minAda
        
        tx = Constraints.mustPayToTheScript datum totalValue
    
    ledgerTx <- submitTxConstraints (orderScript params) tx
    void $ awaitTxConfirmed $ getCardanoTxId ledgerTx
    logInfo @String $ "Limit order created: " ++ show side ++ " " ++ show qty ++ " at price " ++ show priceNum ++ "/" ++ show priceDen

-- Fill an existing order
fillOrder
    :: OrderParams
    -> TxOutRef
    -> OrderDatum
    -> Integer     
    -> Integer     
    -> Integer      
    -> Integer     
    -> Contract w s Text ()
fillOrder params oref datum amount priceNum priceDen feeRebate = do
    let redeemer = Fill amount priceNum priceDen feeRebate
        lookups = Constraints.typedValidatorLookups (orderScript params) <>
                 Constraints.unspentOutputs (Map.singleton oref (Scripts.tyTxOutWithRefScript (orderScript params) datum))
        tx = Constraints.mustSpendScriptOutput oref redeemer
    
    ledgerTx <- submitTxConstraintsWith @Order lookups tx
    void $ awaitTxConfirmed $ getCardanoTxId ledgerTx
    logInfo @String $ "Order filled: " ++ show amount

-- Cancel an order
cancelOrder
    :: OrderParams
    -> TxOutRef
    -> OrderDatum
    -> Contract w s Text ()
cancelOrder params oref datum = do
    let redeemer = Cancel
        lookups = Constraints.typedValidatorLookups (orderScript params) <>
                 Constraints.unspentOutputs (Map.singleton oref (Scripts.tyTxOutWithRefScript (orderScript params) datum))
        tx = Constraints.mustSpendScriptOutput oref redeemer
    
    ledgerTx <- submitTxConstraintsWith @Order lookups tx
    void $ awaitTxConfirmed $ getCardanoTxId ledgerTx
    logInfo @String "Order cancelled"

-- Update an order
updateOrder
    :: OrderParams
    -> TxOutRef
    -> OrderDatum
    -> Integer     
    -> Integer     
    -> Contract w s Text ()
updateOrder params oref datum newRemaining newFeeRebate = do
    let redeemer = Update newRemaining newFeeRebate
        lookups = Constraints.typedValidatorLookups (orderScript params) <>
                 Constraints.unspentOutputs (Map.singleton oref (Scripts.tyTxOutWithRefScript (orderScript params) datum))
        tx = Constraints.mustSpendScriptOutput oref redeemer
    
    ledgerTx <- submitTxConstraintsWith @Order lookups tx
    void $ awaitTxConfirmed $ getCardanoTxId ledgerTx
    logInfo @String $ "Order updated: remaining=" ++ show newRemaining

-- Find active orders
findActiveOrders :: OrderParams -> Contract w s Text [(TxOutRef, ChainIndexTxOut, OrderDatum)]
findActiveOrders params = do
    utxos <- utxosAt (validatorAddress params)
    pure $ filter (isActiveOrder . (\(_,_,d) -> d)) (findOrderUTXOs utxos)
  where
    isActiveOrder :: OrderDatum -> Bool
    isActiveOrder datum = odRemaining datum > 0

-- Helper to find order UTXOs
findOrderUTXOs :: Map.Map TxOutRef ChainIndexTxOut -> [(TxOutRef, ChainIndexTxOut, OrderDatum)]
findOrderUTXOs utxos = 
    Map.foldrWithKey' extractOrder [] utxos
  where
    extractOrder oref txout acc = case getOrderDatum txout of
        Just datum -> (oref, txout, datum) : acc
        Nothing -> acc
    
    getOrderDatum :: ChainIndexTxOut -> Maybe OrderDatum
    getOrderDatum ScriptChainIndexTxOut{_ciTxOutDatum} = do
        Datum d <- either (const Nothing) Just _ciTxOutDatum
        Just (PlutusTx.unsafeFromBuiltinData d)
    getOrderDatum _ = Nothing